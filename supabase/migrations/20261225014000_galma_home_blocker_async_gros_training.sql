
create table if not exists public.galma_home_blocker_gros_training_queue (
  match_id uuid primary key references public.galma_matches(id) on delete cascade,
  queued_at timestamptz not null default now(),
  processed_at timestamptz,
  attempts integer not null default 0,
  last_error text
);
alter table public.galma_home_blocker_gros_training_queue enable row level security;
revoke all on public.galma_home_blocker_gros_training_queue from anon, authenticated;

create or replace function private.galma_home_blocker_train_gros_match_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_gros_id uuid;
begin
  if new.status = 'completed' and new.mode = 'm3x4' then
    select id into v_gros_id
    from public.profiles
    where lower(nickname) = 'gros'
    order by created_at asc
    limit 1;

    if v_gros_id is not null and (new.player1_id = v_gros_id or new.player2_id = v_gros_id) then
      insert into public.galma_home_blocker_gros_training_queue(match_id)
      values (new.id)
      on conflict (match_id) do nothing;
    end if;
  end if;
  return new;
end;
$$;

create or replace function private.galma_home_blocker_process_gros_queue()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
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

      update public.galma_home_blocker_gros_training_queue
      set processed_at = pg_catalog.now(), attempts = attempts + 1, last_error = null
      where match_id = v_item.match_id;
      v_done := v_done + 1;
    exception when others then
      update public.galma_home_blocker_gros_training_queue
      set attempts = attempts + 1, last_error = left(sqlerrm, 1000)
      where match_id = v_item.match_id;
    end;
  end loop;
  return v_done;
end;
$$;

drop trigger if exists galma_home_blocker_train_gros_match_after_complete on public.galma_matches;
create trigger galma_home_blocker_train_gros_match_after_complete
after insert or update of status on public.galma_matches
for each row
when (new.status = 'completed' and new.mode = 'm3x4')
execute function private.galma_home_blocker_train_gros_match_trigger();

insert into public.galma_home_blocker_gros_training_queue(match_id)
select m.id
from public.galma_matches m
join public.profiles p on (p.id = m.player1_id or p.id = m.player2_id)
where lower(p.nickname) = 'gros'
  and m.mode = 'm3x4'
  and m.status = 'completed'
  and not exists (
    select 1 from public.galma_home_blocker_gros_replays r
    where r.source_match_id = m.id
  )
on conflict (match_id) do nothing;

do $$
begin
  if exists (select 1 from cron.job where jobname = 'galma-home-blocker-gros-training') then
    perform cron.unschedule('galma-home-blocker-gros-training');
  end if;
  perform cron.schedule(
    'galma-home-blocker-gros-training',
    '* * * * *',
    'select private.galma_home_blocker_process_gros_queue();'
  );
end;
$$;
