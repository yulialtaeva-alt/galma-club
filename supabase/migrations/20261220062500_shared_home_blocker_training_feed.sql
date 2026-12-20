-- Shared, anonymized training corpus for the Galma Home Guardian.
create schema if not exists galma_private;
revoke all on schema galma_private from public, anon, authenticated;

create table if not exists public.galma_home_blocker_training_feed (
  source_replay_id uuid primary key,
  initial_board jsonb not null,
  moves jsonb not null default '[]'::jsonb,
  outcome text not null check (outcome in ('win','loss','draw')),
  created_at timestamptz not null default now()
);

alter table public.galma_home_blocker_training_feed enable row level security;
revoke all on public.galma_home_blocker_training_feed from anon, authenticated;
grant select on public.galma_home_blocker_training_feed to authenticated;

drop policy if exists "Authenticated players can read anonymized Home Guardian training feed"
  on public.galma_home_blocker_training_feed;
create policy "Authenticated players can read anonymized Home Guardian training feed"
  on public.galma_home_blocker_training_feed
  for select to authenticated
  using (true);

create index if not exists galma_home_blocker_training_feed_created_idx
  on public.galma_home_blocker_training_feed (created_at, source_replay_id);

create or replace function galma_private.publish_home_blocker_training_replay()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if new.bot_key = 'galma_home_blocker_3x4'
     and new.mode = 'm3x4'
     and jsonb_typeof(new.initial_board) = 'array'
     and jsonb_typeof(new.moves) = 'array'
     and new.outcome in ('win','loss','draw') then
    insert into public.galma_home_blocker_training_feed
      (source_replay_id, initial_board, moves, outcome, created_at)
    values
      (new.id, new.initial_board, new.moves, new.outcome, new.ended_at)
    on conflict (source_replay_id) do nothing;
  end if;
  return new;
end;
$$;

revoke all on function galma_private.publish_home_blocker_training_replay() from public, anon, authenticated;

drop trigger if exists galma_home_blocker_publish_training_replay
  on public.galma_home_blocker_replays;
create trigger galma_home_blocker_publish_training_replay
  after insert on public.galma_home_blocker_replays
  for each row execute function galma_private.publish_home_blocker_training_replay();

insert into public.galma_home_blocker_training_feed
  (source_replay_id, initial_board, moves, outcome, created_at)
select id, initial_board, moves, outcome, ended_at
from public.galma_home_blocker_replays
where bot_key = 'galma_home_blocker_3x4'
  and mode = 'm3x4'
  and jsonb_typeof(initial_board) = 'array'
  and jsonb_typeof(moves) = 'array'
  and outcome in ('win','loss','draw')
on conflict (source_replay_id) do nothing;
