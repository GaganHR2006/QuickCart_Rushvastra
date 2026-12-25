# Gate 7.6 · Hosted order verification

Run these steps manually against QuickCart hosted dev. The approved migration
adds the fulfilment function. It does not advance an order or enable Realtime.
Keep the Razorpay test account and a quiet inventory window for these checks.

The 25 December run is complete. The example order is now delivered.
For another run on this project, skip deployment, verify the grants and
replace the example number throughout with a fresh paid test order. Use
`advance_order_status` to move it from `confirmed` to `store_accepted`
before recording the baseline. Use a different order for cancellation.

## 1. Preview and apply

Use PowerShell with the project's cached Supabase CLI (3.7.0). This CLI
defaults to the local stack. The explicit project reference selects hosted
dev and `--skip-vault` leaves Vault settings alone.

```powershell
Set-Location -LiteralPath 'C:\Users\gagan\Desktop\QuickCart'
npx --offline supabase db push --remote=vzbtmnqmbbewcvtyctrp --skip-vault --dry-run
```

Stop if the command fails, the project reference differs, or the preview
lists anything other than `20261225000002_phase7_advance_order_status.sql`.
Supabase may label the main branch of this dev project as production.
Check the reference and branch before confirming the push. Run separately
and confirm only the same single migration.

```powershell
npx --offline supabase db push --remote=vzbtmnqmbbewcvtyctrp --skip-vault
```

In that project's SQL Editor, verify the function and grants. Expect one
row with `security_definer` and `server_can_execute` true, both client flags
false and an empty search path in `proconfig`.

```sql
select p.prosecdef as security_definer, p.proconfig,
       has_function_privilege('service_role', p.oid, 'execute') as server_can_execute,
       has_function_privilege('anon', p.oid, 'execute') as anon_can_execute,
       has_function_privilege('authenticated', p.oid, 'execute') as buyer_can_execute
from pg_proc p
where p.oid = to_regprocedure('public.advance_order_status(uuid,text,text)');
```

## 2. Record a snapshot

Run this query before, after and after replay. Save each result separately.
Change the order number in one place for the second test. Each line is a
distinct product and variant in the order's store. The payment check also
compares the original buyer, total and currency.

```sql
with target as (
  select * from public.orders where order_number = 'QC-20261225-F26518'
), units as (
  select oi.order_id, oi.product_id, oi.variant_id, sum(oi.quantity) as qty
  from public.order_items oi join target o on o.id = oi.order_id
  group by oi.order_id, oi.product_id, oi.variant_id
)
select o.order_number, o.status as order_status, p.status as payment_status,
       (p.user_id = o.user_id and p.amount_paise = o.total_paise
        and p.currency = 'INR') as payment_matches,
       u.product_id, u.variant_id, u.qty, i.stock_quantity, i.reserved_quantity,
       c.used_count as coupon_uses,
       (select count(*) from public.order_status_history h
        where h.order_id = o.id) as history_count,
       (select string_agg(h.to_status, ' -> ' order by h.created_at, h.id)
        from public.order_status_history h where h.order_id = o.id) as history
from target o
join units u on u.order_id = o.id
left join public.inventory i on i.store_id = o.store_id
  and i.product_id = u.product_id and i.variant_id = u.variant_id
left join public.payments p on p.order_id = o.id and p.provider = 'razorpay'
left join public.coupons c on c.id = o.coupon_id
order by u.product_id, u.variant_id;
```

Stop on no rows, missing inventory, insufficient reservation, a payment
mismatch or an unexpected starting status. If another checkout or expiry
changes these SKUs, repeat with isolated test stock before attributing a delta.

## 3. Verify delivery and replay

- [ ] Open My Orders → Active → Track Order. The first order should already
  be `store_accepted` with a `captured` payment. Record its snapshot.
- [ ] Use [the simulator](../supabase/dev-scripts/demo_advance_order.sql) in
  the SQL Editor as the project administrator. Run one call at a time.
  Each call must commit separately. Wait for `applied: true`, the expected
  status and a five-second foreground poll before moving on. If the result
  is unclear, read the snapshot again. Never force a raw status update.

```sql
select public.advance_order_status(
  (select id from public.orders where order_number = 'QC-20261225-F26518'),
  'store_accepted', 'preparing'
) as result;
```

Replace only the last two arguments for each subsequent call.

| Expected | Next | Current timeline step |
| --- | --- | --- |
| store_accepted | preparing | Preparing your order |
| preparing | packed | Order packed |
| packed | rider_assigned | Delivery partner assigned |
| rider_assigned | out_for_delivery | Out for delivery |
| out_for_delivery | delivered | Delivered |

- [ ] Before delivery, inventory should still equal the baseline. After
  delivery, both stock and reserved must equal their respective baseline
  minus `qty` per SKU. Payment stays captured. History grows by five rows,
  with each new step appearing once.
- [ ] Repeat only `out_for_delivery` → `delivered` immediately. Expect
  `applied: false`. The entire snapshot must match the first delivery result.
  Replaying an earlier step after moving on should raise a status mismatch.
- [ ] Return to My Orders. The order should leave Active and appear in Past.
  Open View details and confirm Delivered.

## 4. Verify cancellation on a separate paid test order

- [ ] Place a second small order. Complete Razorpay Test Mode checkout,
  using only test payment details. Verify Payment confirmed. Record the
  new order number and run the snapshot again with it. Expect `confirmed`,
  `captured` and `payment_matches = true`. Record coupon usage if applicable.
- [ ] Replace the placeholder below with that second number and run once.

```sql
select public.advance_order_status(
  (select id from public.orders
   where order_number = 'REPLACE_WITH_SECOND_TEST_ORDER'
     and order_number <> 'QC-20261225-F26518'),
  'confirmed', 'cancelled'
) as result;
```

- [ ] Expect `applied: true`, order `cancelled`, payment `refund_pending`,
  physical stock unchanged, reserved down by `qty` per SKU and one new
  cancellation event. If a coupon was used, its usage drops by one.
- [ ] Repeat the exact same call. Expect `applied: false` and no further
  changes, including coupon usage and history.
- [ ] Check Past → View details for Order cancelled and Refund pending.
  This flag requires manual review. No Razorpay refund is issued here.
