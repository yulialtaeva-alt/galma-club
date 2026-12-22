CREATE OR REPLACE FUNCTION public.galma_can_use_diagonal()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND lower(btrim(p.nickname))='аштт')
 OR EXISTS(SELECT 1 FROM public.galma_league_qualification q WHERE q.player_id=auth.uid() AND q.rank IN('premier','high'));
$function$
;

CREATE OR REPLACE FUNCTION public.galma_create_table(p_mode text, p_time_seconds integer, p_round_seconds integer, p_home_limit integer, p_swap boolean, p_min_rating integer, p_color smallint, p_theme text, p_title text, p_diagonal boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid:=auth.uid();v_id uuid;v_settings jsonb;
begin
 perform public.galma_assert_active_session();
 if v_uid is null then raise exception 'Authentication required';end if;
 perform pg_advisory_xact_lock(hashtextextended(v_uid::text,0));
 if not exists(select 1 from public.profiles p where p.id=v_uid) then raise exception 'Club profile not found';end if;
 if p_mode not in('m3x3','m3x4','tri') or p_time_seconds not in(5,10,15,20)
 or p_round_seconds not in(60,120,180,300) or (p_time_seconds,p_round_seconds) not in((5,60),(10,120),(15,180),(20,300))
 or p_home_limit not in(30,40) or p_min_rating<0 or p_min_rating>1000000 or p_color not in(1,2)
 or p_theme !~ '^th-[a-z0-9-]{1,30}$' then raise exception 'Invalid table settings';end if;
 if coalesce(p_diagonal,false) and (p_mode not in('m3x3','m3x4') or not public.galma_can_use_diagonal()) then
  raise exception 'Diagonal corners are restricted to eligible players and 3x3/3x4 modes';
 end if;
 if p_theme='th-madem' and not(v_uid='a8f60528-510a-46cf-8d90-14aaa3c3ecce'::uuid or exists(
  select 1 from public.profiles p where p.id=v_uid and lower(btrim(p.nickname))='мадем')) then
  raise exception 'Ruby/Onyx theme is restricted to its recipients';
 end if;
 update public.galma_tables t set status='closed',player1_id=null,player2_id=null,owner_id=null,challenger_id=null,
 spectators=array[]::uuid[],wait_expires_at=null,challenge_expires_at=null,revision=revision+1,updated_at=clock_timestamp()
 where t.status='waiting' and t.wait_expires_at is not null and t.wait_expires_at<=clock_timestamp()
 and(t.player1_id=v_uid or t.player2_id=v_uid or t.owner_id=v_uid or v_uid=any(coalesce(t.spectators,array[]::uuid[])));
 if exists(select 1 from public.galma_tables t where t.status<>'closed' and(t.player1_id=v_uid or t.player2_id=v_uid or v_uid=any(t.spectators))) then
  raise exception 'You are already at another table';
 end if;
 v_settings:=jsonb_build_object('time_seconds',p_time_seconds,'round_seconds',p_round_seconds,
 'home_limit',case when coalesce(p_diagonal,false) then 30 else p_home_limit end,'swap',coalesce(p_swap,false),
 'min_rating',p_min_rating,'color',p_color,'theme',p_theme,'diagonal',coalesce(p_diagonal,false));
 insert into public.galma_tables(created_by,owner_id,mode,title,settings,player1_id,player2_id,status,state,wait_expires_at)
 values(v_uid,v_uid,p_mode,left(coalesce(p_title,''),80),v_settings,case when p_color=1 then v_uid else null end,
 case when p_color=2 then v_uid else null end,'waiting',
 jsonb_build_object('board',public.galma_empty_board(),'turn',1,'m1',0,'m2',0,'game_live',false,'move_count',0,'clock_updated_at',now()),
 now()+interval '5 minutes') returning id into v_id;
 return v_id;
end;$function$
;

CREATE OR REPLACE FUNCTION public.galma_find_move_path(p_board jsonb, p_side integer, p_from_row integer, p_from_col integer, p_to_row integer, p_to_col integer, p_diagonal boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
 v_queue jsonb;v_node jsonb;v_path jsonb;v_head integer:=0;
 v_r integer;v_c integer;v_nr integer;v_nc integer;v_mr integer;v_mc integer;v_key text;
 v_visited text[];
 v_dirs integer[][]:=array[array[-1,0],array[1,0],array[0,-1],array[0,1],array[-1,-1],array[-1,1],array[1,-1],array[1,1]];
 v_i integer;v_max_dirs integer:=case when p_diagonal then 8 else 4 end;
begin
 if p_board is null or p_side not in(1,2) or p_from_row not between 0 and 7 or p_from_col not between 0 and 7
 or p_to_row not between 0 and 7 or p_to_col not between 0 and 7 or (p_from_row=p_to_row and p_from_col=p_to_col) then return null; end if;
 if p_board->p_from_row->>p_from_col<>p_side::text or p_board->p_to_row->>p_to_col<>'0' then return null; end if;
 if p_diagonal then
   if abs(p_from_row-p_to_row)=1 and abs(p_from_col-p_to_col)=1 then return jsonb_build_array(jsonb_build_array(p_to_row,p_to_col)); end if;
 elsif abs(p_from_row-p_to_row)+abs(p_from_col-p_to_col)=1 then
   return jsonb_build_array(jsonb_build_array(p_to_row,p_to_col));
 end if;
 v_queue:=jsonb_build_array(jsonb_build_object('r',p_from_row,'c',p_from_col,'path','[]'::jsonb));
 v_visited:=array[p_from_row::text||','||p_from_col::text];
 while v_head<jsonb_array_length(v_queue) loop
  v_node:=v_queue->v_head;v_r:=(v_node->>'r')::integer;v_c:=(v_node->>'c')::integer;
  for v_i in 1..v_max_dirs loop
   v_nr:=v_r+v_dirs[v_i][1]*2;v_nc:=v_c+v_dirs[v_i][2]*2;
   v_mr:=v_r+v_dirs[v_i][1];v_mc:=v_c+v_dirs[v_i][2];
   if v_nr between 0 and 7 and v_nc between 0 and 7 and p_board->v_mr->>v_mc<>'0' and p_board->v_nr->>v_nc='0' then
    v_key:=v_nr::text||','||v_nc::text;
    if not(v_key=any(v_visited)) then
     v_visited:=array_append(v_visited,v_key);
     v_path:=(v_node->'path')||jsonb_build_array(jsonb_build_array(v_nr,v_nc));
     if v_nr=p_to_row and v_nc=p_to_col then return v_path; end if;
     v_queue:=v_queue||jsonb_build_array(jsonb_build_object('r',v_nr,'c',v_nc,'path',v_path));
    end if;
   end if;
  end loop;
  v_head:=v_head+1;
 end loop;
 return null;
end;$function$
;

CREATE OR REPLACE FUNCTION public.galma_submit_move(p_table_id uuid, p_expected_revision bigint, p_from_row integer, p_from_col integer, p_to_row integer, p_to_col integer)
 RETURNS galma_tables
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_table public.galma_tables;
  v_state jsonb;
  v_board jsonb;
  v_clocks jsonb;
  v_side integer;
  v_turn integer;
  v_path jsonb;
  v_now timestamptz := clock_timestamp();
  v_last_move public.galma_table_moves%rowtype;
  v_candidate text;
  v_mirror text;
  v_own_moves integer;
  v_m1 integer;
  v_m2 integer;
  v_elapsed integer;
  v_turn_left integer;
  v_round_left integer;
  v_turn_elapsed integer;
  v_round_elapsed integer;
  v_turn_key text;
  v_round_key text;
  v_total integer;
  v_s1 integer := 0;
  v_s2 integer := 0;
  v_t1 integer := 0;
  v_t2 integer := 0;
  v_r integer;
  v_c integer;
  v_cell text;
  v_result text;
  v_reason text;
  v_move_count integer;
  v_new_revision bigint;
  v_ended boolean := false;
  v_defer_end boolean := false;
BEGIN
  PERFORM public.galma_assert_active_session();
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_table_id is null or p_expected_revision is null then raise exception 'Missing table revision'; end if;
  select * into v_table from public.galma_tables where id=p_table_id for update;
  if not found or v_table.status<>'playing' then raise exception 'Table is not in an active game'; end if;
  if v_table.revision<>p_expected_revision then raise exception 'Table state is outdated; reload the latest position'; end if;
  if v_uid=v_table.player1_id then v_side:=1;
  elsif v_uid=v_table.player2_id then v_side:=2;
  else raise exception 'Only seated players can move'; end if;

  v_state := v_table.state;
  if coalesce((v_state->>'game_live')::boolean,false) is not true then raise exception 'Game is not active'; end if;
  if nullif(v_state->>'match_id','') is null then raise exception 'Server match identifier is missing'; end if;
  v_turn := (v_state->>'turn')::integer;
  if v_turn<>v_side then raise exception 'It is not your turn'; end if;
  v_board := v_state->'board';
  v_m1 := coalesce((v_state->>'m1')::integer,0);
  v_m2 := coalesce((v_state->>'m2')::integer,0);
  v_clocks := v_state->'clocks';
  if v_clocks is null then raise exception 'Game clocks are unavailable'; end if;

  v_turn_key := case when v_side=1 then 't1' else 't2' end;
  v_round_key := case when v_side=1 then 'r1' else 'r2' end;
  v_turn_left := greatest(0,coalesce((v_clocks->>v_turn_key)::integer,0));
  v_round_left := greatest(0,coalesce((v_clocks->>v_round_key)::integer,0));
  v_elapsed := greatest(0,floor(extract(epoch from (v_now-coalesce((v_state->>'clock_updated_at')::timestamptz,v_table.updated_at))))::integer);
  v_turn_elapsed := least(v_elapsed,v_turn_left);
  v_round_elapsed := greatest(0,v_elapsed-v_turn_elapsed);

  if v_round_left<=0 or v_round_elapsed>=v_round_left then
    v_clocks := jsonb_set(v_clocks,array[v_turn_key],to_jsonb(greatest(0,v_turn_left-v_turn_elapsed)),true);
    v_clocks := jsonb_set(v_clocks,array[v_round_key],to_jsonb(greatest(0,v_round_left-v_round_elapsed)),true);
    v_state := jsonb_set(v_state,'{clocks}',v_clocks,true);
    v_state := jsonb_set(v_state,'{game_live}','false'::jsonb,true);
    v_state := jsonb_set(v_state,'{ended_at}',to_jsonb(v_now),true);
    v_state := jsonb_set(v_state,'{result}',jsonb_build_object('winner_side',case when v_side=1 then 2 else 1 end,'reason','timeout'),true);
    update public.galma_tables
      set status='postgame',state=v_state,post_game_expires_at=v_now+interval '40 seconds',
          revision=revision+1,updated_at=v_now
      where id=p_table_id returning * into v_table;
    return v_table;
  end if;

  v_path := public.galma_find_move_path(v_board,v_side,p_from_row,p_from_col,p_to_row,p_to_col,coalesce((v_table.settings->>'diagonal')::boolean,false));
  if v_path is null then raise exception 'Illegal move'; end if;

  v_own_moves := case when v_side=1 then v_m1 else v_m2 end;
  if v_own_moves+1=12 then
    select * into v_last_move
      from public.galma_table_moves
      where table_id=p_table_id
        and match_id=(v_state->>'match_id')::uuid
        and actor_id<>v_uid
      order by seq desc limit 1;
    if found then
      v_candidate := p_from_row::text||','||p_from_col::text||'>'||p_to_row::text||','||p_to_col::text;
      v_mirror := (7-v_last_move.from_row)::text||','||(7-v_last_move.from_col)::text||'>'||
                  (7-v_last_move.to_row)::text||','||(7-v_last_move.to_col)::text;
      if v_candidate=v_mirror then raise exception 'Mirror reply is prohibited on your 12th personal move'; end if;
    end if;
  end if;

  v_board := jsonb_set(v_board,array[p_from_row::text,p_from_col::text],'0'::jsonb,true);
  v_board := jsonb_set(v_board,array[p_to_row::text,p_to_col::text],to_jsonb(v_side),true);
  if v_side=1 then v_m1:=v_m1+1; else v_m2:=v_m2+1; end if;
  v_move_count := coalesce((v_state->>'move_count')::integer,0)+1;
  v_clocks := jsonb_set(v_clocks,array[v_turn_key],to_jsonb((v_table.settings->>'time_seconds')::integer),true);
  v_clocks := jsonb_set(v_clocks,array[v_round_key],to_jsonb(greatest(0,v_round_left-v_round_elapsed)),true);

  v_total := case v_table.mode when 'm3x3' then 9 when 'm3x4' then 12 else 10 end;
  for v_r in 0..7 loop
    for v_c in 0..7 loop
      v_cell := v_board->v_r->>v_c;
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
        v_defer_end:=true;
      else v_result:='1';v_reason:='home'; end if;
    elsif v_m2=v_m1 and v_t2=v_total then
      v_result:='draw';v_reason:='simultaneous_home';
    else v_result:='1';v_reason:='home'; end if;
  elsif v_t2=v_total then
    v_result:='2';v_reason:='home';
  end if;

  if v_result is null and not v_defer_end
     and v_m1>=(v_table.settings->>'home_limit')::integer
     and v_m2>=(v_table.settings->>'home_limit')::integer then
    if v_s1>0 and v_s2>0 then
      if v_s1=v_s2 then v_result:='draw';v_reason:='home_limit_draw';
      elsif v_s1<v_s2 then v_result:='1';v_reason:='home_limit';
      else v_result:='2';v_reason:='home_limit'; end if;
    elsif v_s1>0 then v_result:='2';v_reason:='home_limit';
    elsif v_s2>0 then v_result:='1';v_reason:='home_limit';
    end if;
  end if;

  if v_result is null and not v_defer_end and v_m1>=80 and v_m2>=80 then
    if v_total-v_t1 < v_total-v_t2 then v_result:='1';v_reason:='move_limit';
    elsif v_total-v_t2 < v_total-v_t1 then v_result:='2';v_reason:='move_limit';
    else v_result:='draw';v_reason:='move_limit_draw'; end if;
  end if;

  v_state := jsonb_set(v_state,'{board}',v_board,true);
  v_state := jsonb_set(v_state,'{m1}',to_jsonb(v_m1),true);
  v_state := jsonb_set(v_state,'{m2}',to_jsonb(v_m2),true);
  v_state := jsonb_set(v_state,'{turn}',to_jsonb(case when v_side=1 then 2 else 1 end),true);
  v_state := jsonb_set(v_state,'{move_count}',to_jsonb(v_move_count),true);
  v_state := jsonb_set(v_state,'{clocks}',v_clocks,true);
  v_state := jsonb_set(v_state,'{clock_updated_at}',to_jsonb(v_now),true);
  if v_result is not null then
    v_state := jsonb_set(v_state,'{game_live}','false'::jsonb,true);
    v_state := jsonb_set(v_state,'{ended_at}',to_jsonb(v_now),true);
    v_state := jsonb_set(v_state,'{result}',jsonb_build_object('winner_side',case when v_result='draw' then null else v_result::integer end,'reason',v_reason),true);
    v_ended := true;
  end if;

  v_new_revision := v_table.revision+1;

  -- Write the final move journal row before the postgame status update.
  -- The AFTER UPDATE result trigger validates the complete move count.
  insert into public.galma_table_moves(
    table_id,match_id,seq,actor_id,side,from_row,from_col,to_row,to_col,path,revision
  ) values (
    p_table_id,(v_state->>'match_id')::uuid,v_move_count,v_uid,v_side,
    p_from_row,p_from_col,p_to_row,p_to_col,v_path,v_new_revision
  );

  update public.galma_tables
    set status=case when v_ended then 'postgame' else 'playing' end,
        state=v_state,
        post_game_expires_at=case when v_ended then v_now+interval '40 seconds' else null end,
        revision=v_new_revision,updated_at=v_now
    where id=p_table_id returning * into v_table;
  return v_table;
end;
$function$
;

REVOKE ALL ON FUNCTION public.galma_can_use_diagonal() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.galma_can_use_diagonal() TO authenticated;
REVOKE ALL ON FUNCTION public.galma_create_table(text,integer,integer,integer,boolean,integer,smallint,text,text,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.galma_create_table(text,integer,integer,integer,boolean,integer,smallint,text,text,boolean) TO authenticated;

CREATE TABLE IF NOT EXISTS public.galma_private_gift_messages(
 player_nickname text PRIMARY KEY,message text NOT NULL,
 created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.galma_private_gift_messages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.galma_private_gift_messages FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.galma_private_gift_messages TO authenticated;
DROP POLICY IF EXISTS "Recipient can read private gift message" ON public.galma_private_gift_messages;
CREATE POLICY "Recipient can read private gift message" ON public.galma_private_gift_messages FOR SELECT TO authenticated
USING(EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND lower(btrim(p.nickname))=lower(btrim(player_nickname))));

INSERT INTO public.galma_player_card_gifts(player_key,player_nickname,gift,created_by)
SELECT 'аштт','Аштт',jsonb_build_object('title','Секретный подарок',
'reason','Посылка для адресата. Содержимое пока не раскрывается.','from','Клуб Гальма',
'kind','Памятный','secret',true,'date',to_char(current_date,'DD.MM.YYYY')),p.id
FROM public.profiles p WHERE lower(btrim(p.nickname))='ари'
AND NOT EXISTS(SELECT 1 FROM public.galma_player_card_gifts g WHERE g.player_key='аштт' AND coalesce(g.gift->>'secret','false')='true');
