-- Tighten Casper training eligibility: only substantial, normally completed games.
-- Exclude flag falls, timeouts, early exits, disconnects and technical endings.
-- Home Guardian: reliable shared learning + curated tactical position library.
-- Training only uses completed, substantial games; technical endings are excluded.

create table if not exists public.galma_home_blocker_training_positions (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  mode text not null check (mode in ('m3x3','m3x4','tri')),
  category text not null check (category in ('blockade','detour','bait','gate','wait','escape','home_race','other')),
  title text not null,
  difficulty smallint not null default 1 check (difficulty between 1 and 5),
  board jsonb not null check (jsonb_typeof(board) = 'array' and jsonb_array_length(board) = 8),
  side_to_move smallint not null check (side_to_move in (1,2)),
  objective text not null,
  expected_moves jsonb not null default '[]'::jsonb check (jsonb_typeof(expected_moves) = 'array'),
  explanation text not null default '',
  active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists galma_home_blocker_training_positions_active_idx
  on public.galma_home_blocker_training_positions (mode, category, difficulty)
  where active = true;
alter table public.galma_home_blocker_training_positions enable row level security;
revoke all on public.galma_home_blocker_training_positions from anon, authenticated;
grant select on public.galma_home_blocker_training_positions to authenticated;
drop policy if exists "Authenticated players can read active Home Guardian positions"
  on public.galma_home_blocker_training_positions;
create policy "Authenticated players can read active Home Guardian positions"
  on public.galma_home_blocker_training_positions
  for select to authenticated using (active = true);

create or replace function private.galma_home_blocker_nightly_train()
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_replay record;
  v_move jsonb;
  v_board jsonb;
  v_from text;
  v_to text;
  v_fr integer;
  v_fc integer;
  v_tr integer;
  v_tc integer;
  v_side integer;
  v_source integer;
  v_dest integer;
  v_text text;
  v_hash bigint;
  v_n bigint;
  v_digits text := '0123456789abcdefghijklmnopqrstuvwxyz';
  v_key text;
  v_regret numeric;
  v_reward numeric;
  v_weight numeric;
  v_progress numeric;
  v_count integer := 0;
  v_i integer;
  v_row integer;
  v_col integer;
  v_move_index integer;
  v_move_total integer;
begin
  if not pg_catalog.pg_try_advisory_xact_lock(731043304::bigint) then return 0; end if;
  for v_replay in
    select f.source_replay_id, f.initial_board, f.moves, f.outcome,
           r.move_count, coalesce(r.result_reason,'') as result_reason
    from public.galma_home_blocker_training_feed f
    join public.galma_home_blocker_replays r on r.id = f.source_replay_id
    where not exists (
      select 1 from public.galma_home_blocker_strategy_replays sr
      where sr.replay_id = f.source_replay_id
    )
      and r.move_count >= 20
      and r.result_reason not ilike '%вышло время%'
      and r.result_reason not ilike '%истекло время%'
      and r.result_reason not ilike '%флаг%'
      and r.result_reason not ilike '%тайм-аут%'
      and r.result_reason not ilike '%time out%'
      and r.result_reason not ilike '%timeout%'
      and r.result_reason not ilike '%покинул партию%'
      and r.result_reason not ilike '%досрочно покинул%'
      and r.result_reason not ilike '%offline_queue%'
      and r.result_reason not ilike '%отключил%'
      and r.result_reason not ilike '%соединени%'
      and r.result_reason not ilike '%не смог%'
      and r.result_reason not ilike '%не нашёл%'
      and r.result_reason not ilike '%не удалось%'
      and r.result_reason !~* '(завели все шашки|завершили гонку|ничья|сдался|сдалась|[0-9]+[[:space:]]+ход)'
    order by f.created_at asc
    limit 20
  loop
    if pg_catalog.jsonb_typeof(v_replay.initial_board) <> 'array'
       or pg_catalog.jsonb_array_length(v_replay.initial_board) <> 8
       or pg_catalog.jsonb_typeof(v_replay.moves) <> 'array' then
      continue;
    end if;

    insert into public.galma_home_blocker_strategy_replays(replay_id)
    values (v_replay.source_replay_id)
    on conflict (replay_id) do nothing;
    if not found then continue; end if;

    v_board := v_replay.initial_board;
    v_weight := 1.0;
    v_move_index := 0;
    v_move_total := pg_catalog.jsonb_array_length(v_replay.moves);

    for v_move in select value from pg_catalog.jsonb_array_elements(v_replay.moves)
    loop
      v_move_index := v_move_index + 1;
      v_side := nullif(v_move->>'side','')::integer;
      v_from := coalesce(v_move->>'from','');
      v_to := coalesce(v_move->>'to','');
      if v_from !~ '^[0-7],[0-7]$' or v_to !~ '^[0-7],[0-7]$' or v_side not in (1,2) then
        continue;
      end if;

      v_fr := pg_catalog.split_part(v_from,',',1)::integer;
      v_fc := pg_catalog.split_part(v_from,',',2)::integer;
      v_tr := pg_catalog.split_part(v_to,',',1)::integer;
      v_tc := pg_catalog.split_part(v_to,',',2)::integer;

      if v_side = 2 then
        v_text := '';
        for v_row in 0..7 loop
          for v_col in 0..7 loop
            v_text := v_text || coalesce(v_board->v_row->>v_col,'0');
          end loop;
        end loop;
        v_text := v_text || '|' || v_fr || ',' || v_fc || '>' || v_tr || ',' || v_tc;

        v_hash := 2166136261;
        for v_i in 1..pg_catalog.length(v_text) loop
          v_hash := ((v_hash # pg_catalog.ascii(pg_catalog.substr(v_text,v_i,1))) * 16777619) % 4294967296;
        end loop;

        v_n := v_hash;
        v_key := '';
        if v_n = 0 then
          v_key := '0';
        else
          while v_n > 0 loop
            v_key := pg_catalog.substr(v_digits, (v_n % 36)::integer + 1, 1) || v_key;
            v_n := v_n / 36;
          end loop;
        end if;

        v_progress := 0.65 + 0.35 * greatest(0, least(1,
          (v_move_index - 1)::numeric / greatest(1,v_move_total - 1)
        ));
        v_regret := case v_replay.outcome when 'win' then 0.24 when 'draw' then 0.08 else 0 end;
        v_reward := case v_replay.outcome when 'loss' then 0.24 when 'draw' then 0.08 else 0 end;
        v_regret := greatest(0,least(1,v_regret*v_progress));
        v_reward := greatest(0,least(1,v_reward*v_progress));

        if v_regret > 0 or v_reward > 0 then
          insert into public.galma_home_blocker_strategy_memory(action_key,samples,regret_sum,reward_sum,weight_sum,updated_at)
          values (v_key,1,v_regret*v_weight,v_reward*v_weight,v_weight,pg_catalog.now())
          on conflict (action_key) do update
            set samples = public.galma_home_blocker_strategy_memory.samples + 1,
                regret_sum = public.galma_home_blocker_strategy_memory.regret_sum + excluded.regret_sum,
                reward_sum = public.galma_home_blocker_strategy_memory.reward_sum + excluded.reward_sum,
                weight_sum = public.galma_home_blocker_strategy_memory.weight_sum + excluded.weight_sum,
                updated_at = pg_catalog.now();
        end if;
      end if;

      v_source := coalesce((v_board->v_fr->>v_fc)::integer,0);
      v_dest := coalesce((v_board->v_tr->>v_tc)::integer,0);
      if v_source = v_side and v_dest = 0 then
        v_board := pg_catalog.jsonb_set(v_board, array[v_tr::text,v_tc::text], pg_catalog.to_jsonb(v_source), false);
        v_board := pg_catalog.jsonb_set(v_board, array[v_fr::text,v_fc::text], '0'::jsonb, false);
      end if;
    end loop;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

revoke all on function private.galma_home_blocker_nightly_train() from public, anon, authenticated;
