-- Server-authoritative Casper practice games. The browser never owns the board or bot turn.
alter table public.galma_home_blocker_replays
  add column if not exists source_table_id uuid;

create unique index if not exists galma_home_blocker_replays_source_table_uidx
  on public.galma_home_blocker_replays(source_table_id)
  where source_table_id is not null;

-- Keep Gros's completed winning teacher games independently of the 90-day
-- expiry on the general home-blocker replay archive.
create table if not exists public.galma_casper_gros_teacher_replays (
  source_replay_id uuid primary key,
  initial_board jsonb not null check (jsonb_typeof(initial_board)='array'),
  moves jsonb not null check (jsonb_typeof(moves)='array'),
  outcome text not null check (outcome='win'),
  move_count integer not null check (move_count between 20 and 500),
  created_at timestamptz not null
);

alter table public.galma_casper_gros_teacher_replays enable row level security;
revoke all on table public.galma_casper_gros_teacher_replays from public, anon, authenticated;
grant select on table public.galma_casper_gros_teacher_replays to service_role;

create or replace function private.galma_capture_gros_teacher_replay()
returns trigger
language plpgsql
security definer
set search_path = ''
as $gros_teacher$
declare
  v_teacher_id uuid;
begin
  select p.id into v_teacher_id
    from public.profiles p
   where p.nickname='Gros'
   limit 1;
  if v_teacher_id is null or new.user_id is distinct from v_teacher_id
     or new.bot_key<>'galma_home_blocker_3x4' or new.mode<>'m3x4'
     or new.outcome<>'win' or new.move_count<20
     or jsonb_typeof(new.initial_board)<>'array'
     or jsonb_typeof(new.moves)<>'array' then
    return new;
  end if;

  insert into public.galma_casper_gros_teacher_replays(
    source_replay_id,initial_board,moves,outcome,move_count,created_at
  ) values (
    new.id,new.initial_board,new.moves,new.outcome,new.move_count,new.created_at
  )
  on conflict (source_replay_id) do nothing;
  return new;
end;
$gros_teacher$;

drop trigger if exists galma_capture_gros_teacher_replay on public.galma_home_blocker_replays;
create trigger galma_capture_gros_teacher_replay
after insert on public.galma_home_blocker_replays
for each row execute function private.galma_capture_gros_teacher_replay();

insert into public.galma_casper_gros_teacher_replays(
  source_replay_id,initial_board,moves,outcome,move_count,created_at
)
select r.id,r.initial_board,r.moves,r.outcome,r.move_count,r.created_at
from public.galma_home_blocker_replays r
where r.user_id=(select p.id from public.profiles p where p.nickname='Gros' limit 1)
  and r.bot_key='galma_home_blocker_3x4'
  and r.mode='m3x4' and r.outcome='win' and r.move_count>=20
  and jsonb_typeof(r.initial_board)='array' and jsonb_typeof(r.moves)='array'
on conflict (source_replay_id) do nothing;

revoke all on function private.galma_capture_gros_teacher_replay() from public, anon, authenticated;
grant execute on function private.galma_capture_gros_teacher_replay() to postgres;

create or replace function private.galma_create_casper_table_impl()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_board jsonb := public.galma_initial_board('m3x4');
  v_now timestamptz := clock_timestamp();
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_uid::text, 0));

  if not exists (select 1 from public.profiles p where p.id = v_uid) then
    raise exception 'Club profile not found';
  end if;

  update public.galma_tables t
     set status='closed', player1_id=null, player2_id=null, owner_id=null,
         challenger_id=null, spectators=array[]::uuid[], wait_expires_at=null,
         challenge_expires_at=null, revision=revision+1, updated_at=v_now
   where t.status='waiting' and t.wait_expires_at is not null
     and t.wait_expires_at<=v_now
     and (t.player1_id=v_uid or t.player2_id=v_uid or t.owner_id=v_uid
          or v_uid=any(coalesce(t.spectators,array[]::uuid[])));

  if exists (
    select 1 from public.galma_tables t
    where t.status <> 'closed'
      and (t.player1_id=v_uid or t.player2_id=v_uid
           or v_uid=any(coalesce(t.spectators,array[]::uuid[])))
  ) then
    raise exception 'You are already at another table';
  end if;

  insert into public.galma_tables(
    created_by,owner_id,mode,title,settings,player1_id,player2_id,
    status,state,wait_expires_at
  ) values (
    v_uid,v_uid,'m3x4','Каспер',
    pg_catalog.jsonb_build_object(
      'time_seconds',10,'round_seconds',120,'home_limit',80,
      'swap',false,'min_rating',0,'color',1,'theme','th-classic',
      'diagonal',false,'casper_bot',true,'bot_key','galma_home_blocker_3x4'
    ),
    v_uid,null,'playing',
    pg_catalog.jsonb_build_object(
      'board',v_board,'casper_initial_board',v_board,'turn',1,'m1',0,'m2',0,
      'game_live',true,'move_count',0,'match_id',pg_catalog.gen_random_uuid(),
      'game_started_at',v_now,'clock_updated_at',v_now,
      'clocks',pg_catalog.jsonb_build_object('t1',10,'r1',120,'t2',10,'r2',120)
    ),
    null
  ) returning id into v_id;

  return v_id;
end;
$$;

create or replace function public.galma_create_casper_table()
returns uuid
language sql
security definer
set search_path = ''
as $$
  select private.galma_create_casper_table_impl();
$$;

revoke all on function public.galma_create_casper_table() from public, anon;
grant execute on function public.galma_create_casper_table() to authenticated;

create or replace function private.galma_restart_casper_table_impl(p_table_id uuid)
returns public.galma_tables
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_table public.galma_tables;
  v_board jsonb := public.galma_initial_board('m3x4');
  v_now timestamptz := clock_timestamp();
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into v_table from public.galma_tables where id=p_table_id for update;
  if not found or v_table.settings->>'casper_bot' is distinct from 'true'
     or v_table.player1_id is distinct from v_uid or v_table.player2_id is not null
     or v_table.status not in ('postgame','playing') then
    raise exception 'Casper table cannot be restarted';
  end if;
  if v_table.status='playing' then
    raise exception 'Casper game is still active';
  end if;

  update public.galma_tables
     set status='playing',post_game_expires_at=null,
         state=pg_catalog.jsonb_build_object(
           'board',v_board,'casper_initial_board',v_board,'turn',1,'m1',0,'m2',0,
           'game_live',true,'move_count',0,'match_id',pg_catalog.gen_random_uuid(),
           'game_started_at',v_now,'clock_updated_at',v_now,
           'clocks',pg_catalog.jsonb_build_object('t1',10,'r1',120,'t2',10,'r2',120)
         ),
         revision=revision+1,updated_at=v_now
   where id=p_table_id returning * into v_table;
  return v_table;
end;
$$;

create or replace function public.galma_restart_casper_table(p_table_id uuid)
returns public.galma_tables
language sql
security definer
set search_path = ''
as $$
  select private.galma_restart_casper_table_impl(p_table_id);
$$;

revoke all on function public.galma_restart_casper_table(uuid) from public, anon;
grant execute on function public.galma_restart_casper_table(uuid) to authenticated;

create or replace function private.galma_casper_submit_bot_move_impl(
  p_table_id uuid,
  p_expected_revision bigint,
  p_from_row integer,
  p_from_col integer,
  p_to_row integer,
  p_to_col integer
)
returns public.galma_tables
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_table public.galma_tables;
  v_state jsonb;
  v_board jsonb;
  v_clocks jsonb;
  v_path jsonb;
  v_now timestamptz := clock_timestamp();
  v_turn_left integer;
  v_round_left integer;
  v_elapsed integer;
  v_turn_elapsed integer;
  v_round_elapsed integer;
  v_m1 integer;
  v_m2 integer;
  v_move_count integer;
  v_total integer;
  v_t1 integer := 0;
  v_t2 integer := 0;
  v_s1 integer := 0;
  v_s2 integer := 0;
  v_r integer;
  v_c integer;
  v_tr integer;
  v_tc integer;
  v_cell text;
  v_result integer;
  v_reason text;
  v_new_revision bigint;
  v_has_legal_move boolean := false;
  v_last_move public.galma_table_moves%rowtype;
  v_candidate text;
  v_mirror text;
  v_symmetric boolean := true;
begin
  if pg_catalog.current_setting('request.jwt.claim.role',true) is distinct from 'service_role' then
    raise exception 'Service role required';
  end if;

  if p_table_id is null or p_expected_revision is null then
    raise exception 'Missing Casper table revision';
  end if;
  select * into v_table from public.galma_tables where id=p_table_id for update;
  if not found or v_table.status<>'playing' or v_table.mode<>'m3x4'
     or v_table.settings->>'casper_bot' is distinct from 'true'
     or v_table.player1_id is null or v_table.player2_id is not null then
    raise exception 'Casper table is not active';
  end if;
  if v_table.revision<>p_expected_revision then
    raise exception 'Table state is outdated; reload the latest position';
  end if;

  v_state:=v_table.state;
  if coalesce((v_state->>'game_live')::boolean,false) is not true
     or coalesce((v_state->>'turn')::integer,0)<>2 then
    raise exception 'It is not Casper turn';
  end if;
  v_board:=v_state->'board';
  v_m1:=coalesce((v_state->>'m1')::integer,0);
  v_m2:=coalesce((v_state->>'m2')::integer,0);
  v_move_count:=coalesce((v_state->>'move_count')::integer,0);
  v_clocks:=v_state->'clocks';
  if v_clocks is null then raise exception 'Game clocks are unavailable'; end if;

  v_turn_left:=greatest(0,coalesce((v_clocks->>'t2')::integer,0));
  v_round_left:=greatest(0,coalesce((v_clocks->>'r2')::integer,0));
  v_elapsed:=greatest(0,pg_catalog.floor(extract(epoch from
    (v_now-coalesce((v_state->>'clock_updated_at')::timestamptz,v_table.updated_at))))::integer);
  v_turn_elapsed:=least(v_elapsed,v_turn_left);
  v_round_elapsed:=greatest(0,v_elapsed-v_turn_elapsed);

  if v_round_left<=0 or v_round_elapsed>=v_round_left then
    v_clocks:=pg_catalog.jsonb_set(v_clocks,'{t2}',pg_catalog.to_jsonb(greatest(0,v_turn_left-v_turn_elapsed)),true);
    v_clocks:=pg_catalog.jsonb_set(v_clocks,'{r2}',pg_catalog.to_jsonb(greatest(0,v_round_left-v_round_elapsed)),true);
    v_state:=pg_catalog.jsonb_set(v_state,'{clocks}',v_clocks,true);
    v_state:=pg_catalog.jsonb_set(v_state,'{game_live}','false'::jsonb,true);
    v_state:=pg_catalog.jsonb_set(v_state,'{ended_at}',pg_catalog.to_jsonb(v_now),true);
    v_state:=pg_catalog.jsonb_set(v_state,'{result}',pg_catalog.jsonb_build_object('winner_side',1,'reason','timeout'),true);
    update public.galma_tables set status='postgame',state=v_state,
      post_game_expires_at=v_now+interval '40 seconds',revision=revision+1,updated_at=v_now
      where id=p_table_id returning * into v_table;
    return v_table;
  end if;

  if p_from_row is null and p_from_col is null and p_to_row is null and p_to_col is null then
    for v_r in 0..7 loop
      for v_c in 0..7 loop
        if coalesce(v_board->v_r->>v_c,'0')='2' then
          for v_tr in 0..7 loop
            for v_tc in 0..7 loop
              if public.galma_find_move_path(v_board,2,v_r,v_c,v_tr,v_tc,
                 coalesce((v_table.settings->>'diagonal')::boolean,false)) is not null then
                v_has_legal_move:=true; exit;
              end if;
            end loop;
            if v_has_legal_move then exit; end if;
          end loop;
        end if;
        if v_has_legal_move then exit; end if;
      end loop;
      if v_has_legal_move then exit; end if;
    end loop;
    if v_has_legal_move then raise exception 'Casper still has a legal move'; end if;
    v_state:=pg_catalog.jsonb_set(v_state,'{game_live}','false'::jsonb,true);
    v_state:=pg_catalog.jsonb_set(v_state,'{ended_at}',pg_catalog.to_jsonb(v_now),true);
    v_state:=pg_catalog.jsonb_set(v_state,'{result}',pg_catalog.jsonb_build_object('winner_side',1,'reason','no_moves'),true);
    update public.galma_tables set status='postgame',state=v_state,
      post_game_expires_at=v_now+interval '40 seconds',revision=revision+1,updated_at=v_now
      where id=p_table_id returning * into v_table;
    return v_table;
  end if;

  if p_from_row is null or p_from_col is null or p_to_row is null or p_to_col is null
     or p_from_row not between 0 and 7 or p_from_col not between 0 and 7
     or p_to_row not between 0 and 7 or p_to_col not between 0 and 7 then
    raise exception 'Invalid move coordinates';
  end if;
  v_path:=public.galma_find_move_path(v_board,2,p_from_row,p_from_col,p_to_row,p_to_col,
    coalesce((v_table.settings->>'diagonal')::boolean,false));
  if v_path is null then raise exception 'Illegal Casper move'; end if;

  if v_m2+1=12 then
    for v_r in 0..7 loop
      for v_c in 0..7 loop
        v_cell:=coalesce(v_board->v_r->>v_c,'0');
        if (v_cell='1' and coalesce(v_board->(7-v_r)->>(7-v_c),'0')<>'2')
           or (v_cell='2' and coalesce(v_board->(7-v_r)->>(7-v_c),'0')<>'1')
           or (v_cell='0' and coalesce(v_board->(7-v_r)->>(7-v_c),'0')<>'0') then
          v_symmetric:=false; exit;
        end if;
      end loop;
      if not v_symmetric then exit; end if;
    end loop;
    if v_symmetric then
      select * into v_last_move from public.galma_table_moves
       where table_id=p_table_id and match_id=(v_state->>'match_id')::uuid and side=1
       order by seq desc limit 1;
      if found then
        v_candidate:=p_from_row::text||','||p_from_col::text||'>'||p_to_row::text||','||p_to_col::text;
        v_mirror:=(7-v_last_move.from_row)::text||','||(7-v_last_move.from_col)::text||'>'||
                  (7-v_last_move.to_row)::text||','||(7-v_last_move.to_col)::text;
        if v_candidate=v_mirror then raise exception 'Mirror reply is prohibited on Casper 12th personal move'; end if;
      end if;
    end if;
  end if;

  v_board:=pg_catalog.jsonb_set(v_board,array[p_from_row::text,p_from_col::text],'0'::jsonb,true);
  v_board:=pg_catalog.jsonb_set(v_board,array[p_to_row::text,p_to_col::text],'2'::jsonb,true);
  v_m2:=v_m2+1;
  v_move_count:=v_move_count+1;
  v_clocks:=pg_catalog.jsonb_set(v_clocks,'{t2}',pg_catalog.to_jsonb((v_table.settings->>'time_seconds')::integer),true);
  v_clocks:=pg_catalog.jsonb_set(v_clocks,'{r2}',pg_catalog.to_jsonb(greatest(0,v_round_left-v_round_elapsed)),true);

  v_total:=case v_table.mode when 'm3x3' then 9 when 'm3x4' then 12 else 10 end;
  for v_r in 0..7 loop
    for v_c in 0..7 loop
      v_cell:=v_board->v_r->>v_c;
      if v_cell='1' then
        if public.galma_is_target_home(v_table.mode,1,v_r,v_c) then v_t1:=v_t1+1; end if;
        if public.galma_is_target_home(v_table.mode,2,v_r,v_c) then v_s1:=v_s1+1; end if;
      elsif v_cell='2' then
        if public.galma_is_target_home(v_table.mode,2,v_r,v_c) then v_t2:=v_t2+1; end if;
        if public.galma_is_target_home(v_table.mode,1,v_r,v_c) then v_s2:=v_s2+1; end if;
      end if;
    end loop;
  end loop;

  if v_t1=v_total then
    if v_m2<v_m1 then
      if v_t2=v_total-1 and public.galma_has_move_to_target_home(v_board,2,v_table.mode) then
        null;
      else v_result:=1;v_reason:='home'; end if;
    elsif v_m2=v_m1 and v_t2=v_total then
      v_result:=0;v_reason:='simultaneous_home';
    else v_result:=1;v_reason:='home'; end if;
  elsif v_t2=v_total then
    v_result:=2;v_reason:='home';
  end if;

  if v_result is null and v_m1>=coalesce((v_table.settings->>'home_limit')::integer,80)
     and v_m2>=coalesce((v_table.settings->>'home_limit')::integer,80) then
    if v_s1>0 and v_s2>0 then
      if v_s1=v_s2 then v_result:=0;v_reason:='home_limit_draw';
      elsif v_s1<v_s2 then v_result:=1;v_reason:='home_limit';
      else v_result:=2;v_reason:='home_limit'; end if;
    elsif v_s1>0 then v_result:=2;v_reason:='home_limit';
    elsif v_s2>0 then v_result:=1;v_reason:='home_limit';
    end if;
  end if;

  if v_result is null and v_m1>=80 and v_m2>=80 then
    if v_total-v_t1<v_total-v_t2 then v_result:=1;v_reason:='move_limit';
    elsif v_total-v_t2<v_total-v_t1 then v_result:=2;v_reason:='move_limit';
    else v_result:=0;v_reason:='move_limit_draw'; end if;
  end if;

  v_state:=pg_catalog.jsonb_set(v_state,'{board}',v_board,true);
  v_state:=pg_catalog.jsonb_set(v_state,'{m2}',pg_catalog.to_jsonb(v_m2),true);
  v_state:=pg_catalog.jsonb_set(v_state,'{turn}','1'::jsonb,true);
  v_state:=pg_catalog.jsonb_set(v_state,'{move_count}',pg_catalog.to_jsonb(v_move_count),true);
  v_state:=pg_catalog.jsonb_set(v_state,'{clocks}',v_clocks,true);
  v_state:=pg_catalog.jsonb_set(v_state,'{clock_updated_at}',pg_catalog.to_jsonb(v_now),true);
  if v_result is not null then
    v_state:=pg_catalog.jsonb_set(v_state,'{game_live}','false'::jsonb,true);
    v_state:=pg_catalog.jsonb_set(v_state,'{ended_at}',pg_catalog.to_jsonb(v_now),true);
    v_state:=pg_catalog.jsonb_set(v_state,'{result}',pg_catalog.jsonb_build_object('winner_side',v_result,'reason',v_reason),true);
  end if;

  v_new_revision:=v_table.revision+1;
  insert into public.galma_table_moves(
    table_id,match_id,seq,actor_id,side,from_row,from_col,to_row,to_col,path,revision
  ) values (
    p_table_id,(v_state->>'match_id')::uuid,v_move_count,null,2,
    p_from_row,p_from_col,p_to_row,p_to_col,v_path,v_new_revision
  );

  update public.galma_tables set
    status=case when v_result is null then 'playing' else 'postgame' end,
    state=v_state,
    post_game_expires_at=case when v_result is null then null else v_now+interval '40 seconds' end,
    revision=v_new_revision,updated_at=v_now
  where id=p_table_id returning * into v_table;

  return v_table;
end;
$$;

create or replace function public.galma_casper_submit_bot_move(
  p_table_id uuid,
  p_expected_revision bigint,
  p_from_row integer,
  p_from_col integer,
  p_to_row integer,
  p_to_col integer
)
returns public.galma_tables
language sql
security invoker
set search_path = ''
as $$
  select private.galma_casper_submit_bot_move_impl(
    p_table_id,p_expected_revision,p_from_row,p_from_col,p_to_row,p_to_col
  );
$$;

revoke all on function public.galma_casper_submit_bot_move(uuid,bigint,integer,integer,integer,integer) from public, anon, authenticated;
grant execute on function public.galma_casper_submit_bot_move(uuid,bigint,integer,integer,integer,integer) to service_role;

create or replace function private.galma_capture_casper_replay()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_moves jsonb;
  v_count integer;
  v_winner integer;
begin
  if old.status<>'playing' or new.status<>'postgame'
     or new.settings->>'casper_bot' is distinct from 'true'
     or new.player1_id is null then
    return new;
  end if;

  select count(*),coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'side',mv.side,
    'from',mv.from_row::text||','||mv.from_col::text,
    'to',mv.to_row::text||','||mv.to_col::text
  ) order by mv.seq),'[]'::jsonb)
  into v_count,v_moves
  from public.galma_table_moves mv
  where mv.table_id=new.id and mv.match_id=(new.state->>'match_id')::uuid;

  v_winner:=coalesce((new.state->'result'->>'winner_side')::integer,0);
  if v_count<20 or coalesce(new.state->'result'->>'reason','') not in
     ('home','simultaneous_home','home_limit','home_limit_draw',
      'bot_exit_limit','bot_exit_limit_draw','move_limit','move_limit_draw','surrender') then
    return new;
  end if;
  insert into public.galma_home_blocker_replays(
    user_id,bot_key,bot_nick,mode,outcome,move_count,started_at,ended_at,
    initial_board,final_board,moves,result_reason,source_table_id
  ) values (
    new.player1_id,'galma_home_blocker_3x4','Каспер','m3x4',
    case when v_winner=1 then 'win' when v_winner=2 then 'loss' else 'draw' end,
    v_count,
    coalesce(nullif(new.state->>'game_started_at','')::timestamptz,new.created_at),
    coalesce(nullif(new.state->>'ended_at','')::timestamptz,clock_timestamp()),
    coalesce(new.state->'casper_initial_board',public.galma_initial_board('m3x4')),
    coalesce(new.state->'board',public.galma_initial_board('m3x4')),
    v_moves,new.state->'result'->>'reason',new.id
  )
  on conflict (source_table_id) where source_table_id is not null do nothing;

  return new;
end;
$$;

drop trigger if exists galma_capture_casper_replay on public.galma_tables;
create trigger galma_capture_casper_replay
after update of status on public.galma_tables
for each row
when (old.status='playing' and new.status='postgame' and new.settings->>'casper_bot'='true')
execute function private.galma_capture_casper_replay();


create or replace function private.galma_casper_guard_mirror_reply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $casper_guard$
declare
  v_table public.galma_tables;
  v_board jsonb;
  v_cell text;
  v_mirror_cell text;
  v_r integer;
  v_c integer;
  v_last public.galma_table_moves%rowtype;
  v_candidate text;
  v_mirror text;
  v_symmetric boolean := true;
begin
  if new.seq not in (23,24) then return new; end if;
  select * into v_table from public.galma_tables where id=new.table_id;
  if not found or v_table.settings->>'casper_bot' is distinct from 'true'
     or (v_table.state->>'match_id')::uuid is distinct from new.match_id then
    return new;
  end if;
  v_board:=v_table.state->'board';
  for v_r in 0..7 loop
    for v_c in 0..7 loop
      v_cell:=coalesce(v_board->v_r->>v_c,'0');
      v_mirror_cell:=coalesce(v_board->(7-v_r)->>(7-v_c),'0');
      if (v_cell='1' and v_mirror_cell<>'2')
         or (v_cell='2' and v_mirror_cell<>'1')
         or (v_cell='0' and v_mirror_cell<>'0') then
        v_symmetric:=false; exit;
      end if;
    end loop;
    if not v_symmetric then exit; end if;
  end loop;
  if not v_symmetric then return new; end if;

  select * into v_last from public.galma_table_moves
   where table_id=new.table_id and match_id=new.match_id and side<>new.side
   order by seq desc limit 1;
  if not found then return new; end if;

  v_candidate:=new.from_row::text||','||new.from_col::text||'>'||
               new.to_row::text||','||new.to_col::text;
  v_mirror:=(7-v_last.from_row)::text||','||(7-v_last.from_col)::text||'>'||
            (7-v_last.to_row)::text||','||(7-v_last.to_col)::text;
  if v_candidate=v_mirror then
    raise exception 'Mirror reply is prohibited on the 12th personal move';
  end if;
  return new;
end;
$casper_guard$;

drop trigger if exists galma_casper_guard_mirror_reply on public.galma_table_moves;
create trigger galma_casper_guard_mirror_reply
before insert on public.galma_table_moves
for each row execute function private.galma_casper_guard_mirror_reply();

create or replace function private.galma_casper_apply_exit_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $casper_exit$
declare
  v_m1 integer;
  v_m2 integer;
  v_s1 integer := 0;
  v_s2 integer := 0;
  v_r integer;
  v_c integer;
  v_cell text;
  v_winner integer;
  v_reason text;
begin
  if old.status<>'playing' or new.status<>'playing'
     or new.settings->>'casper_bot' is distinct from 'true'
     or coalesce((new.state->>'game_live')::boolean,false) is not true
     or new.state ? 'result' then
    return new;
  end if;
  v_m1:=coalesce((new.state->>'m1')::integer,0);
  v_m2:=coalesce((new.state->>'m2')::integer,0);
  if v_m1<30 or v_m2<30 then return new; end if;

  for v_r in 0..7 loop
    for v_c in 0..7 loop
      v_cell:=new.state->'board'->v_r->>v_c;
      if v_cell='1' and public.galma_is_target_home(new.mode,2,v_r,v_c) then
        v_s1:=v_s1+1;
      elsif v_cell='2' and public.galma_is_target_home(new.mode,1,v_r,v_c) then
        v_s2:=v_s2+1;
      end if;
    end loop;
  end loop;
  if v_s1=0 and v_s2=0 then return new; end if;

  if v_s1>0 and v_s2>0 then
    if v_s1=v_s2 then v_winner:=0;v_reason:='bot_exit_limit_draw';
    elsif v_s1<v_s2 then v_winner:=1;v_reason:='bot_exit_limit';
    else v_winner:=2;v_reason:='bot_exit_limit'; end if;
  elsif v_s1>0 then v_winner:=2;v_reason:='bot_exit_limit';
  else v_winner:=1;v_reason:='bot_exit_limit'; end if;

  new.state:=pg_catalog.jsonb_set(new.state,'{game_live}','false'::jsonb,true);
  new.state:=pg_catalog.jsonb_set(new.state,'{ended_at}',pg_catalog.to_jsonb(clock_timestamp()),true);
  new.state:=pg_catalog.jsonb_set(new.state,'{result}',pg_catalog.jsonb_build_object('winner_side',v_winner,'reason',v_reason),true);
  new.status:='postgame';
  new.post_game_expires_at:=clock_timestamp()+interval '40 seconds';
  return new;
end;
$casper_exit$;

drop trigger if exists galma_casper_apply_exit_limit on public.galma_tables;
create trigger galma_casper_apply_exit_limit
before update on public.galma_tables
for each row execute function private.galma_casper_apply_exit_limit();


create or replace function private.galma_casper_close_orphan_table()
returns trigger
language plpgsql
security definer
set search_path = ''
as $casper_orphan$
begin
  if old.status='postgame' and new.status='waiting'
     and new.settings->>'casper_bot'='true'
     and new.player1_id is null and new.player2_id is null then
    update public.galma_tables
       set status='closed',owner_id=null,wait_expires_at=null,
           challenge_expires_at=null,revision=revision+1,updated_at=clock_timestamp()
     where id=new.id and status='waiting';
  end if;
  return new;
end;
$casper_orphan$;

drop trigger if exists galma_casper_close_orphan_table on public.galma_tables;
create trigger galma_casper_close_orphan_table
after update of status on public.galma_tables
for each row execute function private.galma_casper_close_orphan_table();

revoke all on function private.galma_casper_close_orphan_table() from public, anon, authenticated;
grant execute on function private.galma_casper_close_orphan_table() to postgres;

revoke all on function private.galma_casper_guard_mirror_reply() from public, anon, authenticated;
revoke all on function private.galma_casper_apply_exit_limit() from public, anon, authenticated;
grant execute on function private.galma_casper_guard_mirror_reply() to postgres;
grant execute on function private.galma_casper_apply_exit_limit() to postgres;
grant usage on schema private to service_role;

revoke all on function private.galma_create_casper_table_impl() from public, anon, authenticated;
revoke all on function private.galma_restart_casper_table_impl(uuid) from public, anon, authenticated;
revoke all on function private.galma_casper_submit_bot_move_impl(uuid,bigint,integer,integer,integer,integer) from public, anon, authenticated;
revoke all on function private.galma_capture_casper_replay() from public, anon, authenticated;
grant execute on function private.galma_create_casper_table_impl() to postgres;
grant execute on function private.galma_restart_casper_table_impl(uuid) to postgres;
grant execute on function private.galma_casper_submit_bot_move_impl(uuid,bigint,integer,integer,integer,integer) to service_role;
grant execute on function private.galma_capture_casper_replay() to postgres;
