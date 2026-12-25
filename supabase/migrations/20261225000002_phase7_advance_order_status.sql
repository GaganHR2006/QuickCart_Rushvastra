-- Gate 7.1. Existing order triggers validate the transition and record history.
create or replace function public.advance_order_status(
  p_order_id uuid, p_expected_status text, p_next_status text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  o public.orders%rowtype;
  pay public.payments%rowtype;
  line record;
  release_items boolean;
  locked_skus integer;
begin
  if p_order_id is null or p_expected_status is null or p_next_status is null
     or p_next_status = p_expected_status then
    raise exception 'A distinct source and destination are required' using errcode = '22023';
  end if;

  -- Same lock order as confirm_payment. A waiting writer sees the committed state.
  select * into o from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;

  if o.status <> p_expected_status then
    -- The transition graph is acyclic. The specific incoming edge must exist.
    if o.status = p_next_status and exists (
      select 1 from public.order_status_history h
      where h.order_id = o.id and h.from_status = p_expected_status
        and h.to_status = p_next_status
    ) then
      return jsonb_build_object('order_id', o.id, 'status', o.status, 'applied', false);
    end if;
    raise exception 'Order status mismatch' using errcode = '22023';
  end if;

  select * into pay from public.payments
    where order_id = o.id and provider = 'razorpay' for update;
  if found and (pay.user_id <> o.user_id or pay.amount_paise <> o.total_paise
                or pay.currency <> 'INR') then
    raise exception 'Payment does not match order' using errcode = '22023';
  end if;

  -- No capture/refund is performed here. Only mirror verified financial outcomes.
  if p_next_status = 'refunded' then
    if pay.status is distinct from 'refunded' then
      raise exception 'Refund has not been recorded' using errcode = '22023';
    end if;
  elsif o.status = 'cancelled' and p_next_status = 'refund_pending' then
    if pay.status is null or pay.status not in ('captured', 'refund_pending') then
      raise exception 'No payment to refund' using errcode = '22023';
    end if;
  elsif not (o.status = 'pending' and p_next_status = 'cancelled') then
    if pay.status is distinct from 'captured' then
      raise exception 'Captured payment required' using errcode = '22023';
    end if;
    if o.status = 'pending' and clock_timestamp() >= o.placed_at + interval '15 minutes' then
      raise exception 'Order has expired' using errcode = '22023';
    end if;
  end if;

  -- The existing BEFORE trigger rejects skipped, reversed or terminal transitions.
  -- Any error below rolls this update and its history entry back together.
  update public.orders set status = p_next_status where id = o.id;

  release_items := p_next_status in ('cancelled', 'refund_pending')
                   and o.status not in ('cancelled', 'delivered');
  if p_next_status = 'delivered' or release_items then
    -- Match place_order: acquire every SKU lock before the first inventory write.
    perform 1 from public.inventory as inv
    where inv.store_id = o.store_id
      and (inv.product_id, inv.variant_id) in (
        select oi.product_id, oi.variant_id from public.order_items as oi
        where oi.order_id = o.id
      )
    order by inv.id for update;
    get diagnostics locked_skus = row_count;
    if locked_skus = 0 or locked_skus <> (
      select count(distinct (product_id, variant_id))
      from public.order_items where order_id = o.id
    ) then
      raise exception 'Missing order items or inventory' using errcode = '23514';
    end if;

    -- Aggregate repeated lines and fail atomically on insufficient reservations.
    for line in
      select i.id, items.product_id, items.variant_id, items.units
      from (
        select product_id, variant_id, sum(quantity) as units
        from public.order_items where order_id = o.id group by product_id, variant_id
      ) items
      left join public.inventory i on i.store_id = o.store_id
        and i.product_id = items.product_id and i.variant_id = items.variant_id
      order by i.id
    loop
      update public.inventory
        set reserved_quantity = reserved_quantity - line.units,
            stock_quantity = stock_quantity -
              case when p_next_status = 'delivered' then line.units else 0 end
        where id = line.id and store_id = o.store_id
          and product_id = line.product_id and variant_id = line.variant_id
          and reserved_quantity >= line.units;
      if not found then
        raise exception 'Missing inventory or insufficient reservation' using errcode = '23514';
      end if;
    end loop;
    if release_items and o.coupon_id is not null then
      update public.coupons set used_count = greatest(0, used_count - 1)
        where id = o.coupon_id;
    end if;
  end if;

  if p_next_status in ('cancelled', 'refund_pending') and pay.status = 'captured' then
    update public.payments set status = 'refund_pending' where id = pay.id;
  end if;
  return jsonb_build_object('order_id', o.id, 'status', p_next_status, 'applied', true);
end;
$$;

revoke all on function public.advance_order_status(uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.advance_order_status(uuid, text, text) to service_role;
