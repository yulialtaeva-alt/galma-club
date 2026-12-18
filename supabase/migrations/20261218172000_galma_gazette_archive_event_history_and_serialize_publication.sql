alter table public.galma_club_chronicle
  add column if not exists gazette_events jsonb not null default '[]'::jsonb;

create or replace function private.galma_gazette_append_event(
  p_message text,
  p_category text default 'club',
  p_metadata jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_issue_id uuid;
  v_category text := coalesce(nullif(btrim(p_category),''),'club');
  v_message text := btrim(coalesce(p_message,''));
  v_meta jsonb := case when jsonb_typeof(coalesce(p_metadata,'{}'::jsonb))='object' then coalesce(p_metadata,'{}'::jsonb) else '{}'::jsonb end;
  v_source_section text := nullif(btrim(v_meta->>'source_section'),'');
  v_source_id text := nullif(btrim(v_meta->>'source_id'),'');
begin
  if v_uid is null or not public.galma_session_is_current() then
    raise exception 'Для публикации события войдите в клуб с активной сессией.' using errcode='42501';
  end if;
  if char_length(v_message)<1 or char_length(v_message)>2000 then
    raise exception 'Длина новости должна быть от 1 до 2000 символов.' using errcode='22023';
  end if;
  if v_category not in ('club','league','match','tournament','gambit','system') then v_category:='club'; end if;

  -- Serialize event appends with issue publication so no event can fall between
  -- the archive snapshot and detaching the previous issue's event rows.
  select id into v_issue_id
  from public.galma_club_chronicle
  where event_type='gazette_issue' and title='GALMA_GAZETTE_LIVE'
  order by occurred_at desc limit 1
  for update;

  if v_source_section is not null and v_source_id is not null then
    insert into public.galma_gazette_events(issue_id,category,message,metadata,created_by,source_section,source_id)
    values(v_issue_id,v_category,v_message,v_meta,v_uid,v_source_section,v_source_id)
    on conflict(source_section,source_id) where source_section is not null and source_id is not null
    do update set issue_id=excluded.issue_id,category=excluded.category,message=excluded.message,metadata=excluded.metadata
    returning id into v_id;
    return v_id;
  end if;

  select id into v_id from public.galma_gazette_events
   where issue_id is not distinct from v_issue_id and category=v_category and message=v_message
     and created_at>now()-interval '2 minutes'
   order by created_at desc limit 1;
  if v_id is not null then return v_id; end if;

  insert into public.galma_gazette_events(issue_id,category,message,metadata,created_by)
  values(v_issue_id,v_category,v_message,v_meta,v_uid)
  returning id into v_id;
  return v_id;
end;
$function$;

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
  v_previous_events jsonb := '[]'::jsonb;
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
      select coalesce(
        jsonb_agg(jsonb_build_object(
          'id',e.id,
          'category',e.category,
          'message',e.message,
          'metadata',e.metadata,
          'created_by',e.created_by,
          'created_at',e.created_at,
          'source_section',e.source_section,
          'source_id',e.source_id
        ) order by e.created_at),
        '[]'::jsonb
      )
      into v_previous_events
      from public.galma_gazette_events e
      where e.issue_id=v_issue_id;

      insert into public.galma_club_chronicle(event_type,title,body,created_by,gazette_events)
      values (
        'gazette_archive',
        'GALMA_GAZETTE_ARCHIVE',
        v_previous_body,
        coalesce(v_previous_created_by,v_uid),
        v_previous_events
      );

      update public.galma_gazette_events
         set issue_id = null
       where issue_id = v_issue_id;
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
