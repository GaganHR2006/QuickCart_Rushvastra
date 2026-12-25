-- Run once on hosted dev. The scheduler needs no app credentials.
create extension if not exists pg_cron;
do $schedule$
begin
  if not exists (select 1 from cron.job
      where jobname = 'quickcart-expire-pending'
         or command ilike '%expire_pending_orders%') then
    perform cron.schedule('quickcart-expire-pending', '* * * * *',
      $$select public.expire_pending_orders(interval '15 minutes')$$);
  end if;
end
$schedule$;
