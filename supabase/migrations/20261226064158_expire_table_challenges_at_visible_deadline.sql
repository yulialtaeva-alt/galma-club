-- Challenge timeout now finalizes at the exact 20-second deadline shown in the UI.
-- The former extra 10-second grace kept the non-responding player attached to the table.

create or replace function public.galma_expire_table_challenge(p_table_id uuid)
 RETURNS galma_tables
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_table public.galma_tables;
  v_challenger uuid;
  v_responder uuid;
  v_is_rematch boolean;
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  select * into v_table
  from public.galma_tables
  where id = p_table_id
  for update;

  if not found then raise exception 'Table not found'; end if;
  if v_table.status <> 'challenge' then return v_table; end if;

  v_challenger := v_table.challenger_id;
  if v_challenger is null then raise exception 'Challenge initiator missing'; end if;
  v_responder := case when v_table.player1_id = v_challenger then v_table.player2_id else v_table.player1_id end;
  if v_responder is null then raise exception 'Challenge opponent missing'; end if;
  if v_uid not in (v_challenger, v_responder) then
    raise exception 'Only table participants can expire this challenge';
  end if;

  -- Expire exactly at the displayed deadline; do not keep the old player seated for an extra grace period.
  if v_table.challenge_expires_at is not null
     and v_table.challenge_expires_at > now() then
    return v_table;
  end if;

  v_is_rematch := nullif(v_table.state->>'match_id', '') is not null;

  update public.galma_tables
  set player1_id = case when v_table.player1_id = v_challenger then v_challenger else null end,
      player2_id = case when v_table.player2_id = v_challenger then v_challenger else null end,
      owner_id = v_challenger,
      spectators = case
        when v_is_rematch then array_append(array_remove(array_remove(coalesce(v_table.spectators, array[]::uuid[]), v_challenger), v_responder), v_responder)
        else array_remove(array_remove(coalesce(v_table.spectators, array[]::uuid[]), v_challenger), v_responder)
      end,
      challenger_id = null,
      status = 'waiting',
      challenge_expires_at = null,
      wait_expires_at = now() + interval '5 minutes',
      state = coalesce(v_table.state, '{}'::jsonb) - 'challenge_wait_remaining_seconds',
      revision = revision + 1,
      updated_at = now()
  where id = p_table_id
  returning * into v_table;

  return v_table;
end;
$function$;

create or replace function public.galma_respond_table_challenge(p_table_id uuid, p_accept boolean)
 RETURNS galma_tables
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid := auth.uid();
 v_table public.galma_tables;
 v_challenger uuid;
 v_match_id uuid := gen_random_uuid();
 v_swap boolean := false;
 v_responder uuid;
 v_remaining integer := 0;
 v_match_series jsonb;
 v_new_state jsonb;
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));
  if p_accept is null then raise exception 'Challenge response is required'; end if;

  select * into v_table from public.galma_tables where id = p_table_id for update;
  if not found or v_table.status <> 'challenge' then raise exception 'No active challenge'; end if;
  if v_uid not in (v_table.player1_id, v_table.player2_id) then raise exception 'Only table participants can answer this challenge'; end if;

  v_challenger := v_table.challenger_id;
  if v_challenger is null then raise exception 'Challenge initiator missing'; end if;
  v_responder := case when v_table.player1_id = v_challenger then v_table.player2_id else v_table.player1_id end;
  if v_responder is null then raise exception 'Challenge opponent missing'; end if;
  v_remaining := greatest(0, coalesce((v_table.state->>'challenge_wait_remaining_seconds')::integer, 0));
  v_match_series := v_table.state->'match_series';

  -- The challenger may explicitly cancel their own outgoing invitation.
  if v_uid = v_challenger then
    if p_accept then raise exception 'The challenger cannot accept their own invitation'; end if;
    update public.galma_tables
    set player1_id = case when v_table.player1_id = v_challenger then v_challenger else null end,
        player2_id = case when v_table.player2_id = v_challenger then v_challenger else null end,
        owner_id = v_challenger,
        spectators = array_remove(array_remove(coalesce(v_table.spectators, array[]::uuid[]), v_challenger), v_responder),
        challenger_id = null, status = 'waiting', challenge_expires_at = null,
        wait_expires_at = now() + interval '5 minutes',
        state = coalesce(v_table.state, '{}'::jsonb) - 'challenge_wait_remaining_seconds',
        revision = revision + 1, updated_at = now()
    where id = p_table_id returning * into v_table;
    return v_table;
  end if;

  if v_uid <> v_responder then raise exception 'Only the invited player can answer this challenge'; end if;

  -- A response after the displayed deadline is late and cannot start a new game.
  if v_table.challenge_expires_at is null or v_table.challenge_expires_at <= now() then
    update public.galma_tables
    set player1_id = case when v_table.player1_id = v_challenger then v_challenger else null end,
        player2_id = case when v_table.player2_id = v_challenger then v_challenger else null end,
        owner_id = v_challenger,
        spectators = array_remove(array_remove(coalesce(v_table.spectators, array[]::uuid[]), v_challenger), v_responder),
        challenger_id = null, status = 'waiting', challenge_expires_at = null,
        wait_expires_at = now() + interval '5 minutes',
        state = coalesce(v_table.state, '{}'::jsonb) - 'challenge_wait_remaining_seconds',
        revision = revision + 1, updated_at = now()
    where id = p_table_id returning * into v_table;
    return v_table;
  elsif not p_accept then
    if nullif(v_table.state->>'match_id', '') is not null then
      update public.galma_tables
      set player1_id = case when v_table.player1_id = v_challenger then v_challenger else null end,
          player2_id = case when v_table.player2_id = v_challenger then v_challenger else null end,
          owner_id = v_challenger,
          spectators = case when v_responder = any(coalesce(v_table.spectators, array[]::uuid[]))
            then coalesce(v_table.spectators, array[]::uuid[]) else array_append(coalesce(v_table.spectators, array[]::uuid[]), v_responder) end,
          challenger_id = null, status = 'waiting', challenge_expires_at = null,
          wait_expires_at = now() + make_interval(secs => v_remaining + 60),
          state = coalesce(v_table.state, '{}'::jsonb) - 'challenge_wait_remaining_seconds',
          revision = revision + 1, updated_at = now()
      where id = p_table_id returning * into v_table;
    else
      update public.galma_tables
      set player1_id = case when v_table.player1_id = v_responder then v_responder else null end,
          player2_id = case when v_table.player2_id = v_responder then v_responder else null end,
          owner_id = v_responder,
          spectators = array_append(
            array_remove(array_remove(coalesce(v_table.spectators, array[]::uuid[]), v_challenger), v_responder),
            v_challenger
          ),
          challenger_id = null, status = 'waiting', challenge_expires_at = null,
          wait_expires_at = now() + make_interval(secs => v_remaining + 60),
          state = coalesce(v_table.state, '{}'::jsonb) - 'challenge_wait_remaining_seconds',
          revision = revision + 1, updated_at = now()
      where id = p_table_id returning * into v_table;
    end if;
    return v_table;
  end if;

  v_swap := coalesce((v_table.settings->>'swap')::boolean, false);
  v_new_state := jsonb_build_object(
    'board', public.galma_initial_board(v_table.mode), 'turn', 1, 'm1', 0, 'm2', 0,
    'game_live', true, 'move_count', 0, 'match_id', v_match_id,
    'game_started_at', now(), 'clock_updated_at', now(),
    'clocks', jsonb_build_object(
      't1', (v_table.settings->>'time_seconds')::integer,
      'r1', (v_table.settings->>'round_seconds')::integer,
      't2', (v_table.settings->>'time_seconds')::integer,
      'r2', (v_table.settings->>'round_seconds')::integer
    )
  );
  if v_match_series is not null then
    v_new_state := v_new_state || jsonb_build_object('match_series', v_match_series);
  end if;

  update public.galma_tables
  set player1_id = case when v_swap then v_table.player2_id else v_table.player1_id end,
      player2_id = case when v_swap then v_table.player1_id else v_table.player2_id end,
      settings = case when v_swap then jsonb_set(v_table.settings, '{color}', '1'::jsonb, true) else v_table.settings end,
      status = 'playing', challenger_id = null, challenge_expires_at = null, wait_expires_at = null,
      state = v_new_state, revision = revision + 1, updated_at = now()
  where id = p_table_id returning * into v_table;
  return v_table;
end;
$function$;
