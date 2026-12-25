-- Server-backed Casper practice sessions. Applied to the Galma Supabase project on 2026-12-25.
create table if not exists public.galma_casper_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_key uuid not null,
  mode text not null default 'm3x4' check (mode='m3x4'),
  board jsonb not null,
  initial_board jsonb not null,
  turn smallint not null default 1 check (turn in (1,2)),
  human_moves integer not null default 0 check (human_moves>=0),
  bot_moves integer not null default 0 check (bot_moves>=0),
  move_count integer not null default 0 check (move_count>=0),
  revision bigint not null default 0 check (revision>=0),
  status text not null default 'playing' check (status in ('playing','completed','abandoned')),
  winner_side smallint check (winner_side in (1,2)),
  result_reason text,
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint galma_casper_sessions_user_client_key unique(user_id,client_key),
  constraint galma_casper_sessions_result_consistency check (
    (status='completed' and ended_at is not null and
      ((winner_side in (1,2)) or (winner_side is null and result_reason in ('simultaneous_home','exit_limit_draw','move_limit_draw'))))
    or (status<>'completed' and winner_side is null and ended_at is null)
  )
);
create unique index if not exists galma_casper_one_active_session_per_user
  on public.galma_casper_sessions(user_id) where status='playing';

create table if not exists public.galma_casper_session_moves (
  session_id uuid not null references public.galma_casper_sessions(id) on delete cascade,
  seq integer not null check (seq>0),
  request_id uuid not null,
  actor_side smallint not null check (actor_side in (1,2)),
  from_row smallint not null check (from_row between 0 and 7),
  from_col smallint not null check (from_col between 0 and 7),
  to_row smallint not null check (to_row between 0 and 7),
  to_col smallint not null check (to_col between 0 and 7),
  path jsonb not null default '[]'::jsonb check (jsonb_typeof(path)='array'),
  board_after jsonb not null,
  revision bigint not null check (revision>0),
  created_at timestamptz not null default now(),
  primary key(session_id,seq),
  unique(session_id,request_id),
  unique(session_id,revision)
);

alter table public.galma_casper_sessions enable row level security;
alter table public.galma_casper_session_moves enable row level security;
drop policy if exists galma_casper_sessions_select_own on public.galma_casper_sessions;
create policy galma_casper_sessions_select_own on public.galma_casper_sessions
  for select to authenticated using (user_id=auth.uid());
drop policy if exists galma_casper_moves_select_own on public.galma_casper_session_moves;
create policy galma_casper_moves_select_own on public.galma_casper_session_moves
  for select to authenticated using (
    exists(select 1 from public.galma_casper_sessions s where s.id=session_id and s.user_id=auth.uid())
  );
revoke all on public.galma_casper_sessions from anon, authenticated;
revoke all on public.galma_casper_session_moves from anon, authenticated;
grant select on public.galma_casper_sessions, public.galma_casper_session_moves to authenticated;

create or replace function public.galma_casper_start_session(p_client_key uuid)
returns public.galma_casper_sessions language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_session public.galma_casper_sessions; v_board jsonb;
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_client_key is null then raise exception 'Client session key required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text,735194));
  select * into v_session from public.galma_casper_sessions where user_id=v_uid and client_key=p_client_key;
  if found then return v_session; end if;
  select * into v_session from public.galma_casper_sessions
    where user_id=v_uid and status='playing' order by started_at desc limit 1 for update;
  if found then return v_session; end if;
  v_board:=public.galma_initial_board('m3x4');
  insert into public.galma_casper_sessions(user_id,client_key,board,initial_board)
    values(v_uid,p_client_key,v_board,v_board) returning * into v_session;
  return v_session;
end;
$$;

create or replace function public.galma_casper_submit_move(
  p_session_id uuid,p_expected_revision bigint,p_request_id uuid,p_actor_side integer,
  p_from_row integer,p_from_col integer,p_to_row integer,p_to_col integer
)
returns public.galma_casper_sessions language plpgsql security definer set search_path=''
as $$
declare
  v_uid uuid:=auth.uid(); v_session public.galma_casper_sessions; v_existing public.galma_casper_session_moves;
  v_path jsonb; v_board jsonb; v_new_revision bigint; v_target1 integer:=0; v_target2 integer:=0;
  v_home1 integer:=0; v_home2 integer:=0; v_winner integer; r integer; c integer;
  v_now timestamptz:=clock_timestamp(); v_outcome text; v_reason text;
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_session_id is null or p_expected_revision is null or p_request_id is null then raise exception 'Session, revision and request id are required'; end if;
  if p_actor_side not in (1,2) then raise exception 'Invalid actor side'; end if;
  if least(p_from_row,p_from_col,p_to_row,p_to_col)<0 or greatest(p_from_row,p_from_col,p_to_row,p_to_col)>7
     or (p_from_row=p_to_row and p_from_col=p_to_col) then raise exception 'Invalid move coordinates'; end if;
  select * into v_session from public.galma_casper_sessions where id=p_session_id and user_id=v_uid for update;
  if not found then raise exception 'Casper session not found'; end if;
  select * into v_existing from public.galma_casper_session_moves where session_id=p_session_id and request_id=p_request_id;
  if found then return v_session; end if;
  if v_session.status<>'playing' then raise exception 'Casper session is not active'; end if;
  if v_session.revision<>p_expected_revision then raise exception 'Casper state is outdated; reload the latest session'; end if;
  if v_session.turn<>p_actor_side then raise exception 'It is not this side''s turn'; end if;
  v_path:=public.galma_find_move_path(v_session.board,p_actor_side,p_from_row,p_from_col,p_to_row,p_to_col,false);
  if v_path is null then raise exception 'Illegal Casper move'; end if;
  v_board:=jsonb_set(v_session.board,array[p_from_row::text,p_from_col::text],'0'::jsonb,true);
  v_board:=jsonb_set(v_board,array[p_to_row::text,p_to_col::text],to_jsonb(p_actor_side),true);
  for r in 0..7 loop for c in 0..7 loop
    if v_board->r->>c='1' then
      if public.galma_is_target_home('m3x4',1,r,c) then v_target1:=v_target1+1; end if;
      if public.galma_is_target_home('m3x4',2,r,c) then v_home1:=v_home1+1; end if;
    elsif v_board->r->>c='2' then
      if public.galma_is_target_home('m3x4',2,r,c) then v_target2:=v_target2+1; end if;
      if public.galma_is_target_home('m3x4',1,r,c) then v_home2:=v_home2+1; end if;
    end if;
  end loop; end loop;
  if v_target1=12 and v_target2=12 then v_reason:='simultaneous_home';
  elsif v_target1=12 then v_winner:=1;v_reason:='home';
  elsif v_target2=12 then v_winner:=2;v_reason:='home';
  elsif v_session.human_moves+(case when p_actor_side=1 then 1 else 0 end)>=30
    and v_session.bot_moves+(case when p_actor_side=2 then 1 else 0 end)>=30
    and (v_home1>0 or v_home2>0) then
    v_winner:=case when v_home1<v_home2 then 1 when v_home2<v_home1 then 2 else null end;
    v_reason:=case when v_winner is null then 'exit_limit_draw' else 'exit_limit' end;
  elsif v_session.human_moves+(case when p_actor_side=1 then 1 else 0 end)>=80
    and v_session.bot_moves+(case when p_actor_side=2 then 1 else 0 end)>=80 then
    v_winner:=case when v_target1>v_target2 then 1 when v_target2>v_target1 then 2 else null end;
    v_reason:=case when v_winner is null then 'move_limit_draw' else 'move_limit' end;
  end if;
  v_new_revision:=v_session.revision+1;
  update public.galma_casper_sessions set board=v_board,turn=case when p_actor_side=1 then 2 else 1 end,
    human_moves=human_moves+case when p_actor_side=1 then 1 else 0 end,
    bot_moves=bot_moves+case when p_actor_side=2 then 1 else 0 end,
    move_count=move_count+1,revision=v_new_revision,
    status=case when v_reason is not null then 'completed' else 'playing' end,
    winner_side=v_winner,result_reason=v_reason,ended_at=case when v_reason is not null then v_now else null end,updated_at=v_now
  where id=p_session_id returning * into v_session;
  insert into public.galma_casper_session_moves(session_id,seq,request_id,actor_side,from_row,from_col,to_row,to_col,path,board_after,revision)
  values(p_session_id,v_session.move_count,p_request_id,p_actor_side,p_from_row,p_from_col,p_to_row,p_to_col,v_path,v_board,v_new_revision);
  if v_session.status='completed' then
    v_outcome:=case when v_winner=1 then 'win' when v_winner=2 then 'loss' else 'draw' end;
    insert into public.galma_home_blocker_replays(user_id,bot_key,bot_nick,mode,outcome,move_count,started_at,ended_at,initial_board,final_board,moves,result_reason)
    select v_uid,'galma_home_blocker_3x4','Каспер','m3x4',v_outcome,v_session.move_count,v_session.started_at,v_session.ended_at,
      v_session.initial_board,v_session.board,
      coalesce(jsonb_agg(jsonb_build_object('side',m.actor_side,'from',m.from_row||','||m.from_col,'to',m.to_row||','||m.to_col) order by m.seq),'[]'::jsonb),
      case when v_reason='home' and v_winner=1 then 'Завели все шашки'
           when v_reason='home' and v_winner=2 then 'Каспер завёл все шашки'
           when v_reason in ('exit_limit','exit_limit_draw') then '30 ходов: ограничение выхода из дома'
           else 'Лимит ходов' end
    from public.galma_casper_session_moves m where m.session_id=p_session_id on conflict do nothing;
  end if;
  return v_session;
end;
$$;
revoke all on function public.galma_casper_start_session(uuid) from public,anon;
revoke all on function public.galma_casper_submit_move(uuid,bigint,uuid,integer,integer,integer,integer,integer) from public,anon;
grant execute on function public.galma_casper_start_session(uuid) to authenticated;
grant execute on function public.galma_casper_submit_move(uuid,bigint,uuid,integer,integer,integer,integer,integer) to authenticated;

create or replace function private.galma_casper_presence_heartbeat(p_active boolean)
returns void language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid();
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_active then
    if not exists(select 1 from public.galma_casper_sessions s where s.user_id=v_uid and s.status='playing')
       and not exists(select 1 from public.galma_tables t where t.status in ('waiting','playing','postgame')
          and (t.player1_id=v_uid or t.player2_id=v_uid) and coalesce(t.settings->>'bot_type','')='casper') then
      delete from public.galma_bot_presence where player_id=v_uid; return;
    end if;
    insert into public.galma_bot_presence(player_id,started_at,last_seen_at)
    values(v_uid,clock_timestamp(),clock_timestamp())
    on conflict(player_id) do update set last_seen_at=excluded.last_seen_at;
  else
    delete from public.galma_bot_presence where player_id=v_uid;
    update public.galma_bot_table_invites set status='cancelled',responded_at=clock_timestamp()
      where invitee_id=v_uid and status='pending';
  end if;
end;
$$;


create or replace function public.galma_casper_finish_session(
  p_session_id uuid,p_expected_revision bigint,p_winner_side integer,p_reason text
)
returns public.galma_casper_sessions language plpgsql security definer set search_path=''
as $$
declare
  v_uid uuid:=auth.uid(); v_session public.galma_casper_sessions; v_outcome text;
begin
  perform public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_winner_side not in (1,2) then raise exception 'A decisive winner is required'; end if;
  if p_reason not in ('bot_no_moves','resignation','timeout') then raise exception 'Unsupported Casper finish reason'; end if;
  select * into v_session from public.galma_casper_sessions where id=p_session_id and user_id=v_uid for update;
  if not found then raise exception 'Casper session not found'; end if;
  if v_session.status='completed' then return v_session; end if;
  if v_session.status<>'playing' then raise exception 'Casper session is not active'; end if;
  if v_session.revision<>p_expected_revision then raise exception 'Casper state is outdated; reload the latest session'; end if;
  update public.galma_casper_sessions set status='completed',winner_side=p_winner_side,result_reason=p_reason,
    ended_at=clock_timestamp(),updated_at=clock_timestamp(),revision=revision+1
  where id=p_session_id returning * into v_session;
  v_outcome:=case when p_winner_side=1 then 'win' else 'loss' end;
  insert into public.galma_home_blocker_replays(user_id,bot_key,bot_nick,mode,outcome,move_count,started_at,ended_at,initial_board,final_board,moves,result_reason)
  select v_uid,'galma_home_blocker_3x4','Каспер','m3x4',v_outcome,v_session.move_count,v_session.started_at,v_session.ended_at,
    v_session.initial_board,v_session.board,
    coalesce(jsonb_agg(jsonb_build_object('side',m.actor_side,'from',m.from_row||','||m.from_col,'to',m.to_row||','||m.to_col) order by m.seq),'[]'::jsonb),
    p_reason
  from public.galma_casper_session_moves m where m.session_id=p_session_id on conflict do nothing;
  return v_session;
end;
$$;
revoke all on function public.galma_casper_finish_session(uuid,bigint,integer,text) from public,anon;
grant execute on function public.galma_casper_finish_session(uuid,bigint,integer,text) to authenticated;
