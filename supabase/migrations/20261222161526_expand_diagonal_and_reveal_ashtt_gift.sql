CREATE OR REPLACE FUNCTION public.galma_can_use_diagonal()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
 SELECT EXISTS(
   SELECT 1 FROM public.profiles p
   WHERE p.id=auth.uid()
     AND lower(btrim(p.nickname)) IN ('аштт','ари','морти')
 )
 OR EXISTS(
   SELECT 1 FROM public.galma_league_qualification q
   WHERE q.player_id=auth.uid() AND q.rank IN ('premier','high')
 );
$function$;

REVOKE ALL ON FUNCTION public.galma_can_use_diagonal() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.galma_can_use_diagonal() TO authenticated;

CREATE OR REPLACE FUNCTION public.galma_create_table(
 p_mode text,p_time_seconds integer,p_round_seconds integer,p_home_limit integer,
 p_swap boolean,p_min_rating integer,p_color smallint,p_theme text,p_title text,p_diagonal boolean
) RETURNS uuid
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
 if coalesce(p_diagonal,false) and not public.galma_can_use_diagonal() then
  raise exception 'Diagonal corners are restricted to eligible players';end if;
 if p_theme='th-madem' and not(v_uid='a8f60528-510a-46cf-8d90-14aaa3c3ecce'::uuid or exists(
  select 1 from public.profiles p where p.id=v_uid and lower(btrim(p.nickname))='мадем')) then
  raise exception 'Ruby/Onyx theme is restricted to its recipients';end if;
 update public.galma_tables t set status='closed',player1_id=null,player2_id=null,owner_id=null,challenger_id=null,
 spectators=array[]::uuid[],wait_expires_at=null,challenge_expires_at=null,revision=revision+1,updated_at=clock_timestamp()
 where t.status='waiting' and t.wait_expires_at is not null and t.wait_expires_at<=clock_timestamp()
 and(t.player1_id=v_uid or t.player2_id=v_uid or t.owner_id=v_uid or v_uid=any(coalesce(t.spectators,array[]::uuid[])));
 if exists(select 1 from public.galma_tables t where t.status<>'closed' and(t.player1_id=v_uid or t.player2_id=v_uid or v_uid=any(t.spectators))) then
  raise exception 'You are already at another table';end if;
 v_settings:=jsonb_build_object('time_seconds',p_time_seconds,'round_seconds',p_round_seconds,
 'home_limit',case when coalesce(p_diagonal,false) then 30 else p_home_limit end,'swap',coalesce(p_swap,false),
 'min_rating',p_min_rating,'color',p_color,'theme',p_theme,'diagonal',coalesce(p_diagonal,false));
 insert into public.galma_tables(created_by,owner_id,mode,title,settings,player1_id,player2_id,status,state,wait_expires_at)
 values(v_uid,v_uid,p_mode,left(coalesce(p_title,''),80),v_settings,case when p_color=1 then v_uid else null end,
 case when p_color=2 then v_uid else null end,'waiting',
 jsonb_build_object('board',public.galma_empty_board(),'turn',1,'m1',0,'m2',0,'game_live',false,'move_count',0,'clock_updated_at',now()),
 now()+interval '5 minutes') returning id into v_id;
 return v_id;
end;$function$;

CREATE OR REPLACE FUNCTION public.galma_reveal_ashtt_gift_after_league()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
 IF NEW.rank IN ('premier','high') THEN
   UPDATE public.galma_player_card_gifts
   SET gift = jsonb_set(
     jsonb_set(
       jsonb_set(gift,'{secret}','false'::jsonb,true),
       '{title}','"Посылка от Печкина"'::jsonb,true
     ),
     '{reason}',to_jsonb('Аштт, вам посылка!'||E'\n\n'||'Здравствуйте. Почтальон Печкин на связи.'||E'\n\n'||
       'Для вас тут кое-что прибыло. Посылка особенная, с секретом, поэтому просто так в руки я её пока не отдам.'||E'\n\n'||
       'Есть одно маленькое условие: прежде чем получить содержимое, придётся заключить перемирие с тем, кого вы записали во враги. Не навсегда, разумеется. В Гальме мир — вещь полезная, но скучать мы вам не дадим.'||E'\n\n'||
       'А пока не пытайтесь заглянуть внутрь. Я за посылкой слежу, печать на месте, любопытных не подпускаю.'||E'\n\n'||
       'Как только условие будет выполнено, тайна перестанет быть тайной.'||E'\n\n'||'С уважением, почтальон Печкин. Посылка ваша. Но порядок есть порядок!'),
     true
   )
   WHERE player_key='аштт' AND coalesce(gift->>'secret','false')='true';
 END IF;
 RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS galma_reveal_ashtt_gift_on_league ON public.galma_league_qualification;
CREATE TRIGGER galma_reveal_ashtt_gift_on_league
AFTER INSERT OR UPDATE OF rank ON public.galma_league_qualification
FOR EACH ROW EXECUTE FUNCTION public.galma_reveal_ashtt_gift_after_league();
REVOKE ALL ON FUNCTION public.galma_reveal_ashtt_gift_after_league() FROM PUBLIC,anon,authenticated;


UPDATE public.galma_private_gift_messages
SET message='Аштт, вам посылка!

Здравствуйте. Почтальон Печкин на связи.

Для вас тут кое-что прибыло. Посылка особенная, с секретом, поэтому просто так в руки я её пока не отдам.

Есть одно маленькое условие: прежде чем получить содержимое, придётся заключить перемирие с тем, кого вы записали во враги. Не навсегда, разумеется. В Гальме мир — вещь полезная, но скучать мы вам не дадим.

А пока не пытайтесь заглянуть внутрь. Я за посылкой слежу, печать на месте, любопытных не подпускаю.

Как только условие будет выполнено, тайна перестанет быть тайной.

С уважением,
почтальон Печкин.
Посылка ваша. Но порядок есть порядок!'
WHERE lower(player_nickname)='аштт';
