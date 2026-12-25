-- Phase 6. Run only on a seeded local database.
-- Never run the global expiry fixture on hosted dev.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, pg_catalog;
select no_plan();

select ok(has_function_privilege('service_role',
  'public.confirm_payment(uuid,uuid,text,text,bigint,text)','EXECUTE'),
  'service_role can confirm');
select ok(not has_function_privilege(r,
  'public.confirm_payment(uuid,uuid,text,text,bigint,text)','EXECUTE'),
  r || ' cannot confirm') from (values ('anon'::text),('authenticated')) v(r);
select ok(not has_function_privilege(r,
  'public.prepare_payment(uuid,uuid,text,bigint)','EXECUTE'),
  r || ' cannot create bindings') from (values ('anon'::text),('authenticated')) v(r);
select ok(p.prosecdef and exists (
    select 1 from unnest(p.proconfig) s where s in ('search_path=""','search_path='))
  and not exists (select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
    where a.grantee = 0 and a.privilege_type = 'EXECUTE'),
  'definer, empty path, no PUBLIC execution')
  from pg_proc p where p.oid =
  'public.confirm_payment(uuid,uuid,text,text,bigint,text)'::regprocedure;

insert into auth.users (id, raw_user_meta_data)
values ('60000000-0000-4000-8000-000000000099','{}');
-- The existing signup trigger creates the profile. Use a seeded test store.
insert into public.orders (id,order_number,user_id,store_id,address_snapshot,
  subtotal_paise,total_paise,placed_at)
select ('60000000-0000-4000-8000-00000000000'||i)::uuid, 'QC-P6-'||i,
  '60000000-0000-4000-8000-000000000099',
  '10000000-0000-4000-8000-000000000001', '{}', 45900, 45900,
  now() - case when i=3 then interval '16 minutes' else interval '0 seconds' end
from generate_series(1,6) i;

insert into public.payments (order_id,user_id,idempotency_key,provider_order_id,amount_paise)
select id,user_id,'order:'||id::text, 'order_T'||right(order_number,1),total_paise
from public.orders where user_id='60000000-0000-4000-8000-000000000099'
  and order_number <> 'QC-P6-6';
update public.orders set status = 'cancelled' where order_number = 'QC-P6-2';

-- Fixture helper exists only within this rolled-back test transaction.
create function public.qc_p6_test_capture(n int, pid text, amount bigint default 45900,
  currency text default 'INR') returns jsonb language sql security invoker as $$
  select public.confirm_payment('60000000-0000-4000-8000-000000000099',
    ('60000000-0000-4000-8000-00000000000'||n)::uuid, 'order_T'||n, pid, amount, currency);
$$;

revoke all on function public.qc_p6_test_capture(int,text,bigint,text)
  from public, anon, authenticated;
grant execute on function public.qc_p6_test_capture(int,text,bigint,text)
  to service_role;

set local role authenticated;
select throws_ok($$select public.confirm_payment(null,null,null,null,null,null)$$,
 '42501',null,'authenticated cannot call directly');
reset role;
set local role anon;
select throws_ok($$select public.confirm_payment(null,null,null,null,null,null)$$,
 '42501',null,'anonymous cannot call directly');
reset role;

set local role service_role;
select is(public.prepare_payment('60000000-0000-4000-8000-000000000098',
 '60000000-0000-4000-8000-000000000006')->>'action','not_found','wrong buyer denied');
select is(public.prepare_payment('60000000-0000-4000-8000-000000000099',
 '60000000-0000-4000-8000-000000000006')->>'action','create','first claim');
select is(public.prepare_payment('60000000-0000-4000-8000-000000000099',
 '60000000-0000-4000-8000-000000000006')->>'action','recover','second caller must not POST');
select is(public.prepare_payment('60000000-0000-4000-8000-000000000099',
 '60000000-0000-4000-8000-000000000006','order_T6',45900)->>'action',
 'bound','provider order attached');
select is(public.prepare_payment('60000000-0000-4000-8000-000000000099',
 '60000000-0000-4000-8000-000000000006')->>'provider_order_id','order_T6','reuses binding');
select throws_ok($$select public.prepare_payment('60000000-0000-4000-8000-000000000099',
 '60000000-0000-4000-8000-000000000006','order_other',45900)$$,
 '22023',null,'cannot replace provider order');

select throws_ok($$select public.confirm_payment('60000000-0000-4000-8000-000000000098',
 '60000000-0000-4000-8000-000000000001','order_T1','pay_A',45900,'INR')$$,
 '42501',null,'wrong owner rejected');
select throws_ok($$select public.confirm_payment('60000000-0000-4000-8000-000000000099',
 '60000000-0000-4000-8000-000000000001','order_T2','pay_A',45900,'INR')$$,
 '42501',null,'wrong order association rejected');
select throws_ok($$select public.qc_p6_test_capture(1,'pay_A',45899)$$,
 '22023',null,'wrong amount rejected');
select throws_ok($$select public.qc_p6_test_capture(1,'pay_A',45900,'USD')$$,
 '22023',null,'wrong currency rejected');
select is(public.qc_p6_test_capture(1,'pay_A')->>'payment_status','captured','first capture');
select is(public.qc_p6_test_capture(1,'pay_A')->>'order_status','confirmed','identical retry');
select throws_ok($$select public.qc_p6_test_capture(1,'pay_B')$$,
 '23505',null,'different payment cannot overwrite capture');
select throws_ok($$select public.qc_p6_test_capture(5,'pay_A')$$,
 '23505',null,'same provider payment cannot pay two orders');

select is(public.qc_p6_test_capture(2,'pay_B')->>'payment_status','refund_pending','cancel won');
select is(public.qc_p6_test_capture(2,'pay_B')->>'payment_status','refund_pending','late replay is stable');
select ok(public.expire_pending_orders(interval '15 minutes') >= 1, 'sweeper ran');
select is(public.qc_p6_test_capture(3,'pay_C')->>'payment_status','refund_pending','expired before callback');
reset role;

-- Simulate expiry between sweeper ticks.
update public.orders set placed_at = now()-interval '16 minutes' where order_number='QC-P6-4';
set local role service_role;
select is(public.qc_p6_test_capture(4,'pay_D')->>'payment_status','refund_pending','overdue without sweep');
select is(public.qc_p6_test_capture(4,'pay_D')->>'order_status','cancelled','overdue replay');
reset role;

select is((select status from public.orders where order_number='QC-P6-1'),
 'confirmed','order persisted as confirmed');
select is((select provider_payment_id from public.payments where provider_order_id='order_T1'),
 'pay_A','payment ID persisted');
select is((select status from public.payments where provider_order_id='order_T1'),
 'captured','capture persisted');
select is((select count(*) from public.order_status_history
 where order_id='60000000-0000-4000-8000-000000000001'
 and from_status='pending' and to_status='confirmed'),1::bigint,'only one history transition');
select is((select count(*) from public.orders o join public.payments p on p.order_id=o.id
 where o.order_number in ('QC-P6-2','QC-P6-3','QC-P6-4')
 and o.status='cancelled' and p.status='refund_pending'
 and p.provider_payment_id in ('pay_B','pay_C','pay_D')),3::bigint,
 'all late captures recorded, all orders remain cancelled');
select is((select count(*) from public.order_status_history h join public.orders o on h.order_id=o.id
 where o.order_number in ('QC-P6-2','QC-P6-3','QC-P6-4')
 and h.to_status='confirmed'),0::bigint,'never confirmed after cancellation');
select is((select count(*) from public.order_status_history h join public.orders o on h.order_id=o.id
 where o.order_number in ('QC-P6-2','QC-P6-3','QC-P6-4')
 and h.to_status='cancelled'),3::bigint,'one cancellation per order');
select is((select status from public.orders where order_number='QC-P6-5'),
 'pending','cross-order replay left order untouched');
select is((select status from public.payments where provider_order_id='order_T5'),
 'created','cross-order replay rolled back payment changes');
select is((select count(*) from public.payments where order_id='60000000-0000-4000-8000-000000000006'
 and idempotency_key='order:60000000-0000-4000-8000-000000000006'
 and amount_paise=45900 and status='created'),1::bigint,'one server-priced row');
select * from finish();
rollback;
