-- Rebuild aggregate strategy memory from eligible replays only.
-- Player profiles, ratings and game archives are not modified.
delete from public.galma_home_blocker_strategy_memory;
delete from public.galma_home_blocker_strategy_replays;

delete from public.galma_home_blocker_training_feed f
using public.galma_home_blocker_replays r
where r.id = f.source_replay_id
  and (
    r.move_count < 20
    or coalesce(r.result_reason,'') ilike '%вышло время%'
    or coalesce(r.result_reason,'') ilike '%истекло время%'
    or coalesce(r.result_reason,'') ilike '%флаг%'
    or coalesce(r.result_reason,'') ilike '%тайм-аут%'
    or coalesce(r.result_reason,'') ilike '%time out%'
    or coalesce(r.result_reason,'') ilike '%timeout%'
    or coalesce(r.result_reason,'') ilike '%покинул партию%'
    or coalesce(r.result_reason,'') ilike '%досрочно покинул%'
    or coalesce(r.result_reason,'') ilike '%offline_queue%'
    or coalesce(r.result_reason,'') ilike '%отключил%'
    or coalesce(r.result_reason,'') ilike '%соединени%'
    or coalesce(r.result_reason,'') ilike '%не смог%'
    or coalesce(r.result_reason,'') ilike '%не нашёл%'
    or coalesce(r.result_reason,'') ilike '%не удалось%'
    or coalesce(r.result_reason,'') !~* '(завели все шашки|завершили гонку|ничья|сдался|сдалась|[0-9]+[[:space:]]+ход)'
  );
