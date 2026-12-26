alter table public.galma_home_blocker_gros_replays
  add column if not exists gros_attack_actions integer not null default 0,
  add column if not exists gros_attack_processed boolean not null default false;

create or replace function private.galma_home_blocker_train_gros_attacks(p_match_id uuid)
returns integer
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_match record;
  v_replay public.galma_home_blocker_gros_replays;
  v_gros_id uuid;
  v_gros_side integer;
  v_gros_outcome text;
  v_board jsonb := '[[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0]]'::jsonb;
  v_move record;
  v_side integer;
  v_fr integer;
  v_fc integer;
  v_tr integer;
  v_tc integer;
  v_piece integer;
  v_text text;
  v_key text;
  v_weight numeric;
  v_reward numeric;
  v_regret numeric;
  v_count integer := 0;
  v_row integer;
  v_col integer;
begin
  select * into v_match
  from public.galma_matches
  where id=p_match_id and mode='m3x4' and status='completed';
  if not found then return 0; end if;

  select id into v_gros_id
  from public.profiles
  where lower(nickname)='gros'
  order by created_at asc limit 1;
  if v_gros_id is null then return 0; end if;

  if v_match.player1_id=v_gros_id then
    v_gros_side:=1;
    v_gros_outcome:=v_match.player1_outcome;
  elsif v_match.player2_id=v_gros_id then
    v_gros_side:=2;
    v_gros_outcome:=case v_match.player1_outcome
      when 'win' then 'loss' when 'loss' then 'win' else 'draw' end;
  else
    return 0;
  end if;

  select * into v_replay
  from public.galma_home_blocker_gros_replays
  where source_match_id=p_match_id
  for update;
  if not found or v_replay.gros_attack_processed then return 0; end if;

  -- Normalize every game so Gros is always the upper-right side (side 2),
  -- exactly as Casper plays in his own 3x4 training table.
  for v_row in 5..7 loop
    for v_col in 0..3 loop
      v_board:=pg_catalog.jsonb_set(v_board,array[v_row::text,v_col::text],'1'::jsonb,false);
    end loop;
  end loop;
  for v_row in 0..2 loop
    for v_col in 4..7 loop
      v_board:=pg_catalog.jsonb_set(v_board,array[v_row::text,v_col::text],'2'::jsonb,false);
    end loop;
  end loop;

  v_weight:=case v_gros_outcome when 'win' then 1.0 when 'draw' then 0.7 else 0.4 end;
  v_reward:=case v_gros_outcome when 'win' then 1.0 when 'draw' then 0.55 else 0.10 end;
  v_regret:=case v_gros_outcome when 'win' then 0.0 when 'draw' then 0.08 else 0.25 end;

  for v_move in
    select side,from_row,from_col,to_row,to_col
    from public.galma_table_moves
    where match_id=p_match_id
    order by seq asc
  loop
    if v_gros_side=1 then
      v_side:=case v_move.side when 1 then 2 else 1 end;
      v_fr:=7-v_move.from_row; v_fc:=7-v_move.from_col;
      v_tr:=7-v_move.to_row; v_tc:=7-v_move.to_col;
    else
      v_side:=v_move.side;
      v_fr:=v_move.from_row; v_fc:=v_move.from_col;
      v_tr:=v_move.to_row; v_tc:=v_move.to_col;
    end if;

    if v_side=2
       and v_fr between 0 and 7 and v_fc between 0 and 7
       and v_tr between 0 and 7 and v_tc between 0 and 7 then
      v_piece:=coalesce((v_board->v_fr->>v_fc)::integer,0);
      if v_piece=2 and coalesce((v_board->v_tr->>v_tc)::integer,0)=0 then
        v_text:='';
        for v_row in 0..7 loop
          for v_col in 0..7 loop
            v_text:=v_text||coalesce(v_board->v_row->>v_col,'0');
          end loop;
        end loop;
        v_text:=v_text||'|'||v_fr||','||v_fc||'>'||v_tr||','||v_tc;
        v_key:=private.galma_home_blocker_hash(v_text);

        insert into public.galma_home_blocker_strategy_memory(
          action_key,samples,regret_sum,reward_sum,weight_sum,updated_at
        ) values (
          v_key,1,v_regret*v_weight,v_reward*v_weight,v_weight,pg_catalog.now()
        )
        on conflict(action_key) do update
          set samples=public.galma_home_blocker_strategy_memory.samples+1,
              regret_sum=public.galma_home_blocker_strategy_memory.regret_sum+excluded.regret_sum,
              reward_sum=public.galma_home_blocker_strategy_memory.reward_sum+excluded.reward_sum,
              weight_sum=public.galma_home_blocker_strategy_memory.weight_sum+excluded.weight_sum,
              updated_at=pg_catalog.now();
        v_count:=v_count+1;
      end if;
    end if;

    if v_side in (1,2)
       and v_fr between 0 and 7 and v_fc between 0 and 7
       and v_tr between 0 and 7 and v_tc between 0 and 7 then
      v_piece:=coalesce((v_board->v_fr->>v_fc)::integer,0);
      if v_piece=v_side and coalesce((v_board->v_tr->>v_tc)::integer,0)=0 then
        v_board:=pg_catalog.jsonb_set(v_board,array[v_tr::text,v_tc::text],pg_catalog.to_jsonb(v_piece),false);
        v_board:=pg_catalog.jsonb_set(v_board,array[v_fr::text,v_fc::text],'0'::jsonb,false);
      end if;
    end if;
  end loop;

  update public.galma_home_blocker_gros_replays
  set gros_attack_actions=v_count,gros_attack_processed=true
  where source_match_id=p_match_id;
  return v_count;
end;
$function$;

create or replace function private.galma_home_blocker_process_gros_queue()
returns integer
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_item record;
  v_done integer := 0;
begin
  if not pg_catalog.pg_try_advisory_xact_lock(731043305::bigint) then
    return 0;
  end if;

  for v_item in
    select match_id
    from public.galma_home_blocker_gros_training_queue
    where processed_at is null and attempts < 5
    order by queued_at asc
    limit 3
    for update skip locked
  loop
    begin
      perform private.galma_home_blocker_train_gros_match(v_item.match_id);
      perform private.galma_home_blocker_train_gros_cells(v_item.match_id);
      perform private.galma_home_blocker_train_gros_attacks(v_item.match_id);

      update public.galma_home_blocker_gros_training_queue
      set processed_at=pg_catalog.now(),attempts=attempts+1,last_error=null
      where match_id=v_item.match_id;
      v_done:=v_done+1;
    exception when others then
      update public.galma_home_blocker_gros_training_queue
      set attempts=attempts+1,last_error=left(sqlerrm,1000)
      where match_id=v_item.match_id;
    end;
  end loop;
  return v_done;
end;
$function$;

do $block$
declare v_id uuid;
begin
  for v_id in select source_match_id from public.galma_home_blocker_gros_replays
  loop
    perform private.galma_home_blocker_train_gros_attacks(v_id);
  end loop;
end;
$block$;
