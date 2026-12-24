
create index if not exists galma_home_blocker_gros_queue_pending_idx
on public.galma_home_blocker_gros_training_queue(queued_at)
where processed_at is null and attempts < 5;
create index if not exists galma_home_blocker_gros_replays_gros_id_idx
on public.galma_home_blocker_gros_replays(gros_id);
create index if not exists galma_home_blocker_gros_replays_defender_id_idx
on public.galma_home_blocker_gros_replays(defender_id);
