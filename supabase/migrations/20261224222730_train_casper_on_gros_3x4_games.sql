create table if not exists public.galma_home_blocker_gros_replays (
  source_match_id uuid primary key references public.galma_matches(id) on delete cascade,
  gros_id uuid not null references public.profiles(id) on delete cascade,
  defender_id uuid not null references public.profiles(id) on delete cascade,
  defender_outcome text not null check (defender_outcome in ('win','loss','draw')),
  source_move_count integer not null default 0,
  trained_actions integer not null default 0,
  created_at timestamptz not null default now()
);

alter table public.galma_home_blocker_gros_replays enable row level security;
revoke all on public.galma_home_blocker_gros_replays from anon, authenticated;

create or replace function private.galma_home_blocker_hash(p_text text)
returns text language plpgsql immutable set search_path = ''
as $$
declare
  v_hash bigint := 2166136261;
  v_i integer;
  v_n bigint;
  v_digits text := '0123456789abcdefghijklmnopqrstuvwxyz';
  v_key text := '';
begin
  for v_i in 1..pg_catalog.length(coalesce(p_text,'')) loop
    v_hash := ((v_hash # pg_catalog.ascii(pg_catalog.substr(p_text,v_i,1))) * 16777619) % 4294967296;
  end loop;
  v_n := v_hash;
  if v_n = 0 then return '0'; end if;
  while v_n > 0 loop
    v_key := pg_catalog.substr(v_digits, (v_n % 36)::integer + 1, 1) || v_key;
    v_n := v_n / 36;
  end loop;
  return v_key;
end;
$$;

create or replace function private.galma_home_blocker_train_gros_match(p_match_id uuid)
returns integer language plpgsql security definer set search_path = ''
as $$
declare
  v_match record;
  v_gros_id uuid;
  v_gros_side integer;
  v_defender_id uuid;
  v_defender_outcome text;
  v_board jsonb := '[[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0],[0,0,0,0,0,0,0,0]]'::jsonb;
  v_move record;
  v_side integer;
  v_fr integer;
  v_fc integer;
  v_tr integer;
  v_tc integer;
  v_piece integer;
  v_prev_side integer := 0;
  v_was_attack boolean := false;
  v_attack boolean;
  v_text text;
  v_key text;
  v_weight numeric;
  v_regret numeric;
  v_reward numeric;
  v_count integer := 0;
  v_row integer;
  v_col integer;
  v_dr integer;
  v_dc integer;
begin
  select * into v_match from public.galma_matches
  where id = p_match_id and mode = 'm3x4' and status = 'completed';
  if not found then return 0; end if;

  select id into v_gros_id from public.profiles
  where lower(nickname) = 'gros' order by created_at asc limit 1;
  if v_gros_id is null then return 0; end if;

  if v_match.player1_id = v_gros_id then
    v_gros_side := 1;
    v_defender_id := v_match.player2_id;
    v_defender_outcome := case v_match.player1_outcome
      when 'win' then 'loss' when 'loss' then 'win' else 'draw' end;
  elsif v_match.player2_id = v_gros_id then
    v_gros_side := 2;
    v_defender_id := v_match.player1_id;
    v_defender_outcome := v_match.player1_outcome;
  else
    return 0;
  end if;
  if v_defender_id is null then return 0; end if;

  insert into public.galma_home_blocker_gros_replays(
    source_match_id,gros_id,defender_id,defender_outcome,source_move_count,trained_actions
  ) values (p_match_id,v_gros_id,v_defender_id,v_defender_outcome,0,0)
  on conflict (source_match_id) do nothing;
  if not found then return 0; end if;

  -- Normalize every replay so Gros is side 1 and the defender is side 2.
  for v_row in 5..7 loop
    for v_col in 0..3 loop
      v_board := pg_catalog.jsonb_set(v_board,array[v_row::text,v_col::text],'1'::jsonb,false);
    end loop;
  end loop;
  for v_row in 0..2 loop
    for v_col in 4..7 loop
      v_board := pg_catalog.jsonb_set(v_board,array[v_row::text,v_col::text],'2'::jsonb,false);
    end loop;
  end loop;

  for v_move in
    select side,from_row,from_col,to_row,to_col
    from public.galma_table_moves where match_id = p_match_id order by seq asc
  loop
    if v_gros_side = 2 then
      v_side := case v_move.side when 1 then 2 else 1 end;
      v_fr := 7-v_move.from_row; v_fc := 7-v_move.from_col;
      v_tr := 7-v_move.to_row; v_tc := 7-v_move.to_col;
    else
      v_side := v_move.side;
      v_fr := v_move.from_row; v_fc := v_move.from_col;
      v_tr := v_move.to_row; v_tc := v_move.to_col;
    end if;

    if v_side = 2 and v_prev_side = 1
      and v_fr between 0 and 7 and v_fc between 0 and 7
      and v_tr between 0 and 7 and v_tc between 0 and 7 then
      v_weight := case when v_was_attack then 1.0 else 0.45 end;
      v_regret := case v_defender_outcome when 'loss' then 0.30 when 'draw' then 0.06 else 0 end;
      v_reward := case v_defender_outcome when 'win' then 0.65 when 'draw' then 0.28 else 0 end;

      v_text := '';
      for v_row in 0..7 loop
        for v_col in 0..7 loop
          v_text := v_text || coalesce(v_board->v_row->>v_col,'0');
        end loop;
      end loop;
      v_text := v_text || '|' || v_fr || ',' || v_fc || '>' || v_tr || ',' || v_tc;
      v_key := private.galma_home_blocker_hash(v_text);

      insert into public.galma_home_blocker_strategy_memory(
        action_key,samples,regret_sum,reward_sum,weight_sum,updated_at
      ) values (v_key,1,v_regret*v_weight,v_reward*v_weight,v_weight,pg_catalog.now())
      on conflict (action_key) do update
        set samples = public.galma_home_blocker_strategy_memory.samples + 1,
            regret_sum = public.galma_home_blocker_strategy_memory.regret_sum + excluded.regret_sum,
            reward_sum = public.galma_home_blocker_strategy_memory.reward_sum + excluded.reward_sum,
            weight_sum = public.galma_home_blocker_strategy_memory.weight_sum + excluded.weight_sum,
            updated_at = pg_catalog.now();
      v_count := v_count + 1;
    end if;

    v_piece := coalesce((v_board->v_fr->>v_fc)::integer,0);
    if v_piece = v_side and coalesce((v_board->v_tr->>v_tc)::integer,0) = 0 then
      v_board := pg_catalog.jsonb_set(v_board,array[v_tr::text,v_tc::text],pg_catalog.to_jsonb(v_piece),false);
      v_board := pg_catalog.jsonb_set(v_board,array[v_fr::text,v_fc::text],'0'::jsonb,false);
    end if;

    v_attack := false;
    if v_side = 1 then
      if (v_tr = 3 and v_tc between 4 and 7) or (v_tc = 3 and v_tr between 0 and 2) then
        v_attack := true;
      else
        for v_dr in -1..1 loop
          for v_dc in -1..1 loop
            if abs(v_dr)+abs(v_dc)=1
              and v_tr+v_dr between 0 and 7 and v_tc+v_dc between 0 and 7
              and coalesce((v_board->(v_tr+v_dr)->>(v_tc+v_dc))::integer,0)=2 then
              v_attack := true;
            end if;
          end loop;
        end loop;
      end if;
    end if;
    v_was_attack := v_attack;
    v_prev_side := v_side;
  end loop;

  update public.galma_home_blocker_gros_replays
  set source_move_count=coalesce(v_match.move_count,0),trained_actions=v_count
  where source_match_id=p_match_id;
  return v_count;
end;
$$;

create or replace function private.galma_home_blocker_train_gros_match_trigger()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.status='completed' and new.mode='m3x4' then
    perform private.galma_home_blocker_train_gros_match(new.id);
  end if;
  return new;
end;
$$;

drop trigger if exists galma_home_blocker_train_gros_match_after_complete on public.galma_matches;
create trigger galma_home_blocker_train_gros_match_after_complete
after insert or update of status, completed_at on public.galma_matches
for each row when (new.status='completed' and new.mode='m3x4')
execute function private.galma_home_blocker_train_gros_match_trigger();

do $$
declare r record;
begin
  for r in
    select id from public.galma_matches
    where mode='m3x4' and status='completed'
      and (player1_id in (select id from public.profiles where lower(nickname)='gros')
        or player2_id in (select id from public.profiles where lower(nickname)='gros'))
    order by completed_at asc
  loop
    perform private.galma_home_blocker_train_gros_match(r.id);
  end loop;
end;
$$;
