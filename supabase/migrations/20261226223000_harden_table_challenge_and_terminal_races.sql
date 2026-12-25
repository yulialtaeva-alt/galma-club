do $$
declare
  v_def text;
begin
  v_def := pg_get_functiondef('public.galma_respond_table_challenge(uuid,boolean)'::regprocedure);
  if position('v_table.challenge_expires_at<=now()' in v_def)=0 then
    raise exception 'Challenge response expiry anchor not found';
  end if;
  v_def := replace(v_def,'v_table.challenge_expires_at<=now()','v_table.challenge_expires_at<=now()-interval ''3 seconds''');
  execute v_def;

  v_def := pg_get_functiondef('public.galma_expire_table_challenge(uuid)'::regprocedure);
  if position('v_table.challenge_expires_at>now()' in v_def)=0 then
    raise exception 'Challenge expiry guard anchor not found';
  end if;
  v_def := replace(v_def,'v_table.challenge_expires_at>now()','v_table.challenge_expires_at>now()-interval ''3 seconds''');
  execute v_def;

  v_def := pg_get_functiondef('public.galma_sweep_expired_tables()'::regprocedure);
  if position('challenge_expires_at<=now()' in v_def)=0 then
    raise exception 'Challenge sweep expiry anchor not found';
  end if;
  v_def := replace(v_def,'challenge_expires_at<=now()','challenge_expires_at<=now()-interval ''3 seconds''');
  execute v_def;

  v_def := pg_get_functiondef('public.galma_surrender_match(uuid)'::regprocedure);
  if position('v_table.status = ''postgame''' in v_def)=0 then
    raise exception 'Surrender postgame idempotency anchor not found';
  end if;
  v_def := replace(v_def,
    'if v_table.status = ''postgame''
     and v_table.state->''result''->>''reason'' = ''surrender''
     and v_table.state->''result''->>''resigned_player_id'' = v_uid::text then
    return v_table;
  end if;',
    'if v_table.status = ''postgame''
     and v_table.state->''result''->>''reason'' in (''surrender'',''resignation'',''timeout'',''draw_agreement'')
     and v_uid in (v_table.player1_id,v_table.player2_id) then
    return v_table;
  end if;');
  execute v_def;

  v_def := pg_get_functiondef('public.galma_leave_table(uuid)'::regprocedure);
  if position('if v_table.status = ''playing''' in v_def)=0 then
    raise exception 'Leave postgame anchor not found';
  end if;
  v_def := replace(v_def,
    '  if v_table.status = ''playing''
     and coalesce((v_table.state->>''game_live'')::boolean, false)
     and v_uid in (v_table.player1_id, v_table.player2_id) then',
    '  if v_table.status = ''postgame'' then
    if v_uid = v_table.player1_id then
      update public.galma_tables
        set player1_id = null, challenger_id = null,
            owner_id = player2_id,
            status = case when player2_id is null then ''closed'' else ''postgame'' end,
            spectators = case when player2_id is null then ''{}''::uuid[] else spectators end,
            wait_expires_at = null,
            post_game_expires_at = case when player2_id is null then null else post_game_expires_at end,
            revision = revision + 1, updated_at = v_now
        where id = p_table_id returning * into v_table;
    elsif v_uid = v_table.player2_id then
      update public.galma_tables
        set player2_id = null, challenger_id = null,
            owner_id = player1_id,
            status = case when player1_id is null then ''closed'' else ''postgame'' end,
            spectators = case when player1_id is null then ''{}''::uuid[] else spectators end,
            wait_expires_at = null,
            post_game_expires_at = case when player1_id is null then null else post_game_expires_at end,
            revision = revision + 1, updated_at = v_now
        where id = p_table_id returning * into v_table;
    else
      update public.galma_tables
        set spectators = array_remove(spectators, v_uid),
            revision = revision + 1, updated_at = v_now
        where id = p_table_id returning * into v_table;
    end if;
    return v_table;
  end if;

  if v_table.status = ''playing''
     and coalesce((v_table.state->>''game_live'')::boolean, false)
     and v_uid in (v_table.player1_id, v_table.player2_id) then');
  execute v_def;
end $$;
