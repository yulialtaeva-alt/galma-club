-- Galma chat ownership deletion and cross-chat reports.
create table if not exists public.galma_message_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  source_type text not null check (source_type in ('lobby','table','observatory')),
  source_message_id uuid not null,
  source_context_id uuid,
  message_author_id uuid,
  message_snapshot text not null check (char_length(message_snapshot) between 1 and 1000),
  reason text not null default '' check (char_length(reason) <= 500),
  status text not null default 'new' check (status in ('new','reviewing','resolved','dismissed')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null,
  unique (reporter_id, source_type, source_message_id)
);

create index if not exists galma_message_reports_status_created_idx
  on public.galma_message_reports(status, created_at desc);
create index if not exists galma_message_reports_context_idx
  on public.galma_message_reports(source_type, source_context_id, created_at desc);

alter table public.galma_message_reports enable row level security;
revoke all on public.galma_message_reports from anon;
grant select, insert, update on public.galma_message_reports to authenticated;

drop policy if exists "Galma admins can delete lobby messages" on public.galma_lobby_messages;
drop policy if exists "Authors can delete own Galma lounge messages" on public.galma_lobby_messages;
create policy "Authors can delete own Galma lounge messages"
  on public.galma_lobby_messages for delete to authenticated
  using (author_id = (select auth.uid()) and galma_session_is_current());

drop policy if exists "Players can submit own message reports" on public.galma_message_reports;
create policy "Players can submit own message reports"
  on public.galma_message_reports for insert to authenticated
  with check (
    reporter_id = (select auth.uid())
    and public.galma_check_active_session()
  );

drop policy if exists "Galma admins can read message reports" on public.galma_message_reports;
create policy "Galma admins can read message reports"
  on public.galma_message_reports for select to authenticated
  using (
    public.galma_check_active_session()
    and exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid())
        and (p.role = 'admin' or p.nickname = 'Ари')
    )
  );

drop policy if exists "Galma admins can update message reports" on public.galma_message_reports;
create policy "Galma admins can update message reports"
  on public.galma_message_reports for update to authenticated
  using (
    public.galma_check_active_session()
    and exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid())
        and (p.role = 'admin' or p.nickname = 'Ари')
    )
  )
  with check (
    public.galma_check_active_session()
    and exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid())
        and (p.role = 'admin' or p.nickname = 'Ари')
    )
  );
