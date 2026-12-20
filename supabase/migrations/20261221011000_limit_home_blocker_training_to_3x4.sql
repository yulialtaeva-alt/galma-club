-- The Home Guardian currently plays only 3x4. Keep the tactical
-- position library scoped to that supported mode until other bot modes exist.
alter table public.galma_home_blocker_training_positions
  drop constraint if exists galma_home_blocker_training_positions_mode_check;
alter table public.galma_home_blocker_training_positions
  add constraint galma_home_blocker_training_positions_mode_check
  check (mode = 'm3x4');
