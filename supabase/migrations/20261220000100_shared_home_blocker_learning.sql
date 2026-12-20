-- Shared training corpus for Galma Club's Home Guardian bot.
-- Apply once in the Supabase SQL Editor.
-- Only board positions, moves and outcomes are exposed; player IDs are not returned.

create or replace function public.galma_home_blocker_shared_learning()
returns table (
  id text,
  initial_board jsonb,
  moves jsonb,
  outcome text
)
language sql
stable
security definer
set search_path = public
as $$
  select
    r.id::text,
    r.initial_board,
    r.moves,
    r.outcome
  from public.galma_home_blocker_replays as r
  where r.bot_key = 'galma_home_blocker_3x4'
  order by r.ended_at desc
  limit 5000;
$$;

revoke all on function public.galma_home_blocker_shared_learning() from public;
grant execute on function public.galma_home_blocker_shared_learning() to authenticated;
