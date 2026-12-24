-- Train Casper from Gros's completed human-vs-human games in 3x4 only.
-- Gros is normalized to side 2 so the existing nightly strategy trainer
-- learns his choices regardless of which seat/color he used.
create or replace function galma_private.publish_gros_teacher_replay()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_teacher_id uuid := '10e67b1a-1610-425d-b9ae-b70ae920cc9c'::uuid;
  v_teacher_is_p1 boolean;
  v_outcome text;
  v_reason text;
  v_board jsonb;
  v_moves jsonb;
  v_replay_id uuid;
begin
  if new.mode <> 'm3x4'
     or (new.player1_id <> v_teacher_id and new.player2_id <> v_teacher_id)
     or coalesce(new.move_count,0) < 1
     or jsonb_typeof(new.initial_board) <> 'array'
     or jsonb_typeof(new.moves) <> 'array' then
    return new;
  end if;

  v_reason := lower(coalesce(new.result->>'reason',''));
  if v_reason ~ '(timeout|time.?out|flag|disconnect|connection|left|abandon|покинул|вышло время|истекло|флаг|соединени|досрочно)' then
    return new;
  end if;
  if v_reason not in ('home','race','surrender','resign','resignation','draw','goal','') then
    return new;
  end if;

  v_teacher_is_p1 := new.player1_id = v_teacher_id;
  v_outcome := case
    when new.player1_outcome = 'draw' then 'draw'
    when v_teacher_is_p1 and new.player1_outcome = 'win' then 'win'
    when v_teacher_is_p1 and new.player1_outcome = 'loss' then 'loss'
    when not v_teacher_is_p1 and new.player1_outcome = 'loss' then 'win'
    when not v_teacher_is_p1 and new.player1_outcome = 'win' then 'loss'
    else null
  end;
  if v_outcome is null then return new; end if;

  if v_teacher_is_p1 then
    select jsonb_agg(
      (select jsonb_agg(
        case e.value
          when '1' then '2'::jsonb
          when '2' then '1'::jsonb
          else to_jsonb(e.value::integer)
        end order by e.ordinality
      ) from jsonb_array_elements_text(r.value) with ordinality e(value,ordinality))
      order by r.ordinality
    ) into v_board
    from jsonb_array_elements(new.initial_board) with ordinality r(value,ordinality);
  else
    v_board := new.initial_board;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'side', case when v_teacher_is_p1
      then case (m.value->>'side')::integer when 1 then 2 when 2 then 1 else null end
      else (m.value->>'side')::integer end,
    'from', (m.value->>'from_row') || ',' || (m.value->>'from_col'),
    'to', (m.value->>'to_row') || ',' || (m.value->>'to_col')
  ) order by (m.value->>'seq')::integer),'[]'::jsonb)
  into v_moves
  from jsonb_array_elements(new.moves) m(value);

  v_replay_id := substring(md5(new.match_id::text || ':' || v_teacher_id::text),1,32)::uuid;

  insert into public.galma_home_blocker_replays(
    id,user_id,bot_key,bot_nick,mode,outcome,move_count,started_at,ended_at,
    initial_board,final_board,moves,result_reason,expires_at
  ) values (
    v_replay_id,v_teacher_id,'galma_home_blocker_3x4','Каспер · учитель Gros','m3x4',
    v_outcome,new.move_count,new.started_at,new.ended_at,
    v_board,v_board,v_moves,
    'Партия учителя Gros завершена: ' || coalesce(new.result->>'reason','обычное завершение'),
    now()+interval '10 years'
  ) on conflict (id) do nothing;

  return new;
end;
$function$;

revoke all on function galma_private.publish_gros_teacher_replay() from public, anon, authenticated;

drop trigger if exists galma_match_replays_gros_teacher on public.galma_match_replays;
create trigger galma_match_replays_gros_teacher
after insert or update on public.galma_match_replays
for each row execute function galma_private.publish_gros_teacher_replay();

-- The teacher feed includes every normally completed game, not only 20+ move games.
-- Keep the existing nightly analyzer's threshold aligned with that policy.
do $
declare
  v_def text;
begin
  select pg_get_functiondef('private.galma_home_blocker_nightly_train()'::regprocedure) into v_def;
  v_def := replace(v_def, 'and r.move_count >= 20', 'and r.move_count >= 1');
  execute v_def;
end;
$;

-- Backfill already archived Gros 3x4 games; deterministic replay IDs prevent duplicates.
update public.galma_match_replays
set archived_at = archived_at
where mode='m3x4'
  and (player1_id='10e67b1a-1610-425d-b9ae-b70ae920cc9c'::uuid
       or player2_id='10e67b1a-1610-425d-b9ae-b70ae920cc9c'::uuid);
