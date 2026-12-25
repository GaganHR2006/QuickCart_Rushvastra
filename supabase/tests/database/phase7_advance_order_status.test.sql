-- Local seeded Supabase only. All fixtures and stock changes roll back.
begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists pgrowlocks with schema extensions;
set local search_path = extensions, public, pg_catalog;
select no_plan();

select ok(p.prosecdef and exists (
    select 1 from unnest(p.proconfig) s where s in ('search_path=""','search_path='))
  and not exists (select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
                  where a.grantee = 0 and a.privilege_type = 'EXECUTE'),
  'definer, empty search path, no PUBLIC execution')
from pg_proc p where p.oid = 'public.advance_order_status(uuid,text,text)'::regprocedure;
select ok(has_function_privilege('service_role',
  'public.advance_order_status(uuid,text,text)','execute'), 'service role has execute');
set local role anon;
select throws_ok($$select public.advance_order_status(null,null,null)$$,
  '42501',null,'anon cannot advance');
reset role;
set local role authenticated;
select throws_ok($$select public.advance_order_status(null,null,null)$$,
  '42501',null,'authenticated cannot advance');
reset role;

create function pg_temp.oid7(n int) returns uuid language sql immutable as $$
  select ('70000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.step7(n int, src text, dst text) returns boolean language sql as $$
  select (public.advance_order_status(pg_temp.oid7(n),src,dst)->>'applied')::boolean
$$;

grant execute on function pg_temp.step7(int,text,text),pg_temp.oid7(int) to service_role;

insert into auth.users (id,raw_user_meta_data) values (pg_temp.oid7(99),'{}');
insert into public.coupons(id,code,discount_type,discount_value,used_count,valid_from,valid_until)
values (pg_temp.oid7(98),'P7-CANCEL','flat_paise',100,2,now()-interval '1 day',now()+interval '1 day');

-- Use two local seeded SKUs. Split the first into two order lines to test aggregation.
create temporary table skus7 as
select id,product_id,variant_id,row_number() over (order by id) as seq
from public.inventory where store_id='10000000-0000-4000-8000-000000000001'
order by id limit 2;
select is((select count(*) from skus7),2::bigint,'two local seeded SKUs');
update public.inventory set stock_quantity=100, reserved_quantity=80
where id in (select id from skus7);
create function pg_temp.stock7() returns int[] language sql as $$
  select array_agg(x.qty order by i.id,x.pos)
  from public.inventory i join pg_temp.skus7 s on s.id=i.id
  cross join lateral (values (1,i.stock_quantity),(2,i.reserved_quantity)) x(pos,qty)
$$;

insert into public.orders(id,order_number,user_id,store_id,address_snapshot,
  subtotal_paise,total_paise,coupon_id,discount_paise)
select pg_temp.oid7(n),'QC-P7-'||n,pg_temp.oid7(99),
  '10000000-0000-4000-8000-000000000001','{}',5000,
  case when n=3 then 4900 else 5000 end,
  case when n=3 then pg_temp.oid7(98) end, case when n=3 then 100 else 0 end
from generate_series(1,18) n;
insert into public.order_items(order_id,product_id,variant_id,product_name_snapshot,
    variant_title_snapshot,sku_snapshot,unit_price_paise,quantity,line_total_paise)
select pg_temp.oid7(n),s.product_id,s.variant_id,'P7 item','P7 variant','P7 SKU',
  1000,v.qty,v.qty*1000
from generate_series(1,18) n cross join (values (1,1),(1,2),(2,2)) v(seq,qty)
join skus7 s on s.seq=v.seq where n<>18;
insert into public.payments(order_id,user_id,idempotency_key,provider_order_id,
    provider_payment_id,amount_paise,status)
select id,user_id,'order:'||id,'order_P7'||n,
  case when n<>16 then 'pay_P7'||n end,total_paise,
  case when n=16 then 'created' else 'captured' end
from public.orders join generate_series(1,18) n on id=pg_temp.oid7(n)
where n not in (2,15);

-- Exercise the complete forward chain as the actual caller.
set local role service_role;
select ok(pg_temp.step7(1,'pending','confirmed'),'record an already captured confirmation');
select ok(pg_temp.step7(1,'confirmed','store_accepted'),'store accepts');
select ok(not pg_temp.step7(1,'confirmed','store_accepted'),'exact replay is a no-op');
select throws_ok($$select pg_temp.step7(1,'confirmed','cancelled')$$,
  '22023','Order status mismatch','stale cancellation rejected');
select throws_ok($$select pg_temp.step7(1,'preparing','store_accepted')$$,
  '22023','Order status mismatch','wrong predecessor is not a replay');
select throws_ok($$select pg_temp.step7(1,'store_accepted','packed')$$,
  '22023',null,'cannot skip preparing');
select throws_ok($$select pg_temp.step7(1,'store_accepted','confirmed')$$,
  '22023',null,'cannot move backward');
select throws_ok($$select pg_temp.step7(1,null,'preparing')$$,
  '22023',null,'null expected status rejected');
select throws_ok($$select pg_temp.step7(1,'store_accepted','store_accepted')$$,
  '22023',null,'self-transition rejected');
select throws_ok($$select pg_temp.step7(100,'confirmed','store_accepted')$$,
  'P0002',null,'missing order rejected');
reset role;
select is((select status from public.orders where id=pg_temp.oid7(1)),
  'store_accepted','mismatch preserved order');
select is((select count(*) from public.order_status_history where order_id=pg_temp.oid7(1)),
  3::bigint,'no extra history on replay or rejected updates');
select is(pg_temp.stock7(),array[100,80,100,80],'stock and reservations unchanged');
select is((select status from public.payments where order_id=pg_temp.oid7(1)),
  'captured','stale cancellation did not flag payment');

select ok(pg_temp.step7(1,'store_accepted','preparing'),'preparing');
select ok(pg_temp.step7(1,'preparing','packed'),'packed');
select ok(pg_temp.step7(1,'packed','rider_assigned'),'rider assigned');
select ok(pg_temp.step7(1,'rider_assigned','out_for_delivery'),'out for delivery');
select is(pg_temp.stock7(),array[100,80,100,80],'no stock consumed before delivery');

-- Second SKU shortage must roll back the first SKU, history and order together.
update public.inventory set reserved_quantity=1 where id=(select id from skus7 where seq=2);
select throws_ok($$select pg_temp.step7(1,'out_for_delivery','delivered')$$,
  '23514',null,'insufficient reservation rejected');
select is(pg_temp.stock7(),array[100,80,100,1],'multi-SKU failure rolled back');
select is((select status from public.orders where id=pg_temp.oid7(1)),
  'out_for_delivery','failed delivery rolled back order');
update public.inventory set reserved_quantity=80 where id=(select id from skus7 where seq=2);
-- Observe actual backend row locks before the first inventory UPDATE begins.
-- Reset observations per operation. No persistent triggers or objects survive.
create temporary table lock_observations7 (locked int);
create function pg_temp.check_prelock7() returns trigger language plpgsql as $$
begin
  insert into pg_temp.lock_observations7
  select count(*) from extensions.pgrowlocks('public.inventory') l
    join public.inventory i on i.ctid=l.locked_row
    join pg_temp.skus7 s on s.id=i.id
  where pg_backend_pid()=any(l.pids) and 'For Update'=any(l.modes);
  return null;
end;
$$;
create trigger check_prelock7 before update on public.inventory
  for each statement execute function pg_temp.check_prelock7();

set local role service_role;
select ok(pg_temp.step7(1,'out_for_delivery','delivered'),'delivered');
select ok(not pg_temp.step7(1,'out_for_delivery','delivered'),'second delivery did nothing');
reset role;
select is((select min(locked) from lock_observations7),2,
  'delivery holds both SKU locks before the first update');
drop trigger check_prelock7 on public.inventory;
select is(pg_temp.stock7(),array[97,77,98,78],'each SKU consumed exactly once from both counters');
select is((select count(*) from public.order_status_history where order_id=pg_temp.oid7(1)
  and to_status='delivered'),1::bigint,'one recorded delivery');
select throws_ok($$select pg_temp.step7(1,'delivered','cancelled')$$,
  '22023',null,'delivery cannot be cancelled');
select ok(pg_temp.step7(1,'delivered','refund_pending'),'refund review after delivery');
select is(pg_temp.stock7(),array[97,77,98,78],'post-delivery review never re-releases or restocks');
select throws_ok($$select pg_temp.step7(1,'refund_pending','refunded')$$,
  '22023',null,'cannot claim an unverified refund');
update public.payments set status='refunded' where order_id=pg_temp.oid7(1);
select ok(pg_temp.step7(1,'refund_pending','refunded'),'record an already completed refund');
select throws_ok($$select pg_temp.step7(1,'refunded','preparing')$$,
  '22023',null,'terminal order cannot restart');
select throws_ok($$select pg_temp.step7(2,'pending','confirmed')$$,
  '22023',null,'no payment cannot confirm');
select ok(pg_temp.step7(2,'pending','cancelled'),'unpaid pending cancellation');
select is(pg_temp.stock7(),array[97,74,98,76],'pending cancellation only releases reservations');

-- Orders 3..8 and 9..14 cover all six cancellation and refund branches.
create temporary table branches7 as
select n, (array['confirmed','store_accepted','preparing','packed',
  'rider_assigned','out_for_delivery'])[1+(n-3)%6] as src,
  case when n<9 then 'cancelled' else 'refund_pending' end as dst
from generate_series(3,14) n;
update public.orders set status='confirmed'
where user_id=pg_temp.oid7(99) and status='pending';
do $$
declare
  dest text;
  stages text[] := array['confirmed','store_accepted','preparing','packed',
                         'rider_assigned','out_for_delivery'];
begin
  foreach dest in array stages[2:6] loop
    update public.orders o set status=dest from branches7 b
    where o.id=pg_temp.oid7(b.n) and array_position(stages,b.src)>=array_position(stages,dest);
  end loop;
end;
$$;
truncate lock_observations7;
create trigger check_prelock7 before update on public.inventory
  for each statement execute function pg_temp.check_prelock7();
select ok(pg_temp.step7(3,'confirmed','cancelled'),'confirmed -> cancelled');
drop trigger check_prelock7 on public.inventory;
select is((select min(locked) from lock_observations7),2,
  'store cancellation holds both SKU locks before the first update');
select ok(pg_temp.step7(n,src,dst),src||' -> '||dst) from branches7 where n<>3 order by n;
select ok(not pg_temp.step7(3,'confirmed','cancelled'),'store cancellation replay did nothing');
select is((select count(*) from branches7 b join public.orders o on o.id=pg_temp.oid7(b.n)
  join public.payments p on p.order_id=o.id where o.status=b.dst and p.status='refund_pending'),
  12::bigint,'all store cancellations and direct refund reviews flagged the payment');
select is(pg_temp.stock7(),array[97,38,98,52],'all releases exactly once, no physical stock lost');
select is((select used_count from public.coupons where id=pg_temp.oid7(98)),
  1,'coupon use restored exactly once');
select is((select count(*) from public.order_status_history
  where order_id=pg_temp.oid7(3) and to_status='cancelled'),1::bigint,'one cancellation event');
select ok(pg_temp.step7(3,'cancelled','refund_pending'),'cancelled to refund pending');
update public.payments set status='refunded' where order_id=pg_temp.oid7(4);
select ok(pg_temp.step7(4,'cancelled','refunded'),'cancelled to recorded refund');
select is(pg_temp.stock7(),array[97,38,98,52],'refund updates do not affect reservations twice');
select is((select count(distinct (h.from_status,h.to_status)) from public.order_status_history h
  join public.orders o on o.id=h.order_id where o.user_id=pg_temp.oid7(99)
  and h.from_status is not null),24::bigint,'all 24 legal edges recorded');

select throws_ok(format('select pg_temp.step7(15,%L,%L)','confirmed',dst),
  '22023','Captured payment required','unpaid confirmed order cannot move to '||dst)
from (values ('store_accepted'),('cancelled'),('refund_pending')) d(dst);
select throws_ok($$select pg_temp.step7(16,'confirmed','store_accepted')$$,
  '22023','Captured payment required','created payment is not captured');
update public.payments set status='authorized' where order_id=pg_temp.oid7(16);
select throws_ok($$select pg_temp.step7(16,'confirmed','store_accepted')$$,
  '22023','Captured payment required','authorization alone cannot start fulfilment');
update public.payments set amount_paise=1 where order_id=pg_temp.oid7(17);
select throws_ok($$select pg_temp.step7(17,'confirmed','store_accepted')$$,
  '22023',null,'wrong payment total rejected');
select throws_ok($$select pg_temp.step7(18,'confirmed','cancelled')$$,
  '23514',null,'missing order lines fail closed');
select is((select count(*) from public.orders where id in
  (pg_temp.oid7(15),pg_temp.oid7(16),pg_temp.oid7(17),pg_temp.oid7(18))
  and status='confirmed'),4::bigint,'rejections left orders untouched');
select is(pg_temp.stock7(),array[97,38,98,52],'rejections left inventory untouched');
select * from finish();
rollback;
