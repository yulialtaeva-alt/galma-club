-- Preserve the previously published Gazette issue as an immutable archive entry.
-- The live issue keeps its stable id; event rows remain linked to that issue.
create or replace function private.galma_gazette_publish_issue(p_issue jsonb)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_issue_id uuid;
  v_previous_body text;
  v_previous_created_by uuid;
begin
  if v_uid is null or not public.galma_session_is_current() then
    raise exception 'Сессия клуба не активна.' using errcode = '42501';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = v_uid and p.role = 'admin'
  ) then
    raise exception 'Редакция доступна только администраторам клуба.' using errcode = '42501';
  end if;

  if jsonb_typeof(p_issue) <> 'object'
     or length(coalesce(p_issue->>'headline','')) = 0 then
    raise exception 'Выпуск не содержит заголовка.' using errcode = '22023';
  end if;

  select id, body, created_by
    into v_issue_id, v_previous_body, v_previous_created_by
    from public.galma_club_chronicle
   where event_type = 'gazette_issue'
     and title = 'GALMA_GAZETTE_LIVE'
   order by occurred_at desc
   limit 1
   for update;

  if v_issue_id is null then
    insert into public.galma_club_chronicle(event_type,title,body,created_by)
    values ('gazette_issue','GALMA_GAZETTE_LIVE',p_issue::text,v_uid)
    returning id into v_issue_id;

    update public.galma_gazette_events
       set issue_id = v_issue_id
     where issue_id is null;
  else
    if v_previous_body is distinct from p_issue::text then
      insert into public.galma_club_chronicle(event_type,title,body,created_by)
      values ('gazette_archive','GALMA_GAZETTE_ARCHIVE',v_previous_body,coalesce(v_previous_created_by,v_uid));
    end if;

    update public.galma_club_chronicle
       set body = p_issue::text,
           created_by = v_uid,
           occurred_at = now(),
           updated_at = now()
     where id = v_issue_id;
  end if;

  return v_issue_id;
end;
$function$;
