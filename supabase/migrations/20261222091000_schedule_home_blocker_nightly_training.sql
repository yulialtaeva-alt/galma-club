-- Ensure the shared Casper strategy model is actually trained every night.
create extension if not exists pg_cron with schema pg_catalog;

do $$
declare
  v_job_id bigint;
begin
  select jobid into v_job_id
  from cron.job
  where jobname = 'galma-home-blocker-nightly-training'
  limit 1;

  if v_job_id is not null then
    perform cron.unschedule(v_job_id);
  end if;

  perform cron.schedule(
    'galma-home-blocker-nightly-training',
    '0 3 * * *',
    'select private.galma_home_blocker_nightly_train();'
  );
end;
$$;
