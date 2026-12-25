-- Phase 6: Razorpay test-mode payment binding and capture.
-- Existing payments has unique idempotency_key, provider_order_id and
-- provider_payment_id. Abort the migration on conflicting legacy data.

create unique index payments_one_razorpay_order
  on public.payments (order_id) where provider = 'razorpay';

-- A durable, non-public single-writer claim closes the gap between the
-- database transaction and POST /orders. It contains no credentials.
create schema if not exists quickcart_internal;
revoke all on schema quickcart_internal from public, anon, authenticated;
create table quickcart_internal.razorpay_claims (
  order_id uuid primary key references public.orders(id) on delete restrict,
  claimed_at timestamptz not null default clock_timestamp()
);
alter table quickcart_internal.razorpay_claims enable row level security;
revoke all on quickcart_internal.razorpay_claims
  from public, anon, authenticated, service_role;

-- First call returns create, recover or reuse. Second call binds a provider
-- order that the Edge Function obtained directly from the API. The claim is
-- intentionally durable across timeouts. No network I/O inside SQL.
create function public.prepare_payment(
  p_user_id uuid,
  p_order_id uuid,
  p_bind text default null,
  p_expected_paise bigint default null
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  o public.orders%rowtype;
  p public.payments%rowtype;
  mode text;
  open_now boolean;
begin
  select * into o from public.orders
    where id = p_order_id and user_id = p_user_id for update;
  if not found then return jsonb_build_object('action','not_found'); end if;
  open_now := o.status = 'pending'
    and o.placed_at + interval '15 minutes' > clock_timestamp();
  if not open_now and p_bind is null then
    return jsonb_build_object('action','closed');
  end if;
  if o.total_paise < 100 or o.total_paise > 9007199254740991
     or char_length(o.order_number) not between 1 and 40 then
    return jsonb_build_object('action','unsupported');
  end if;
  select * into p from public.payments
    where order_id = o.id and provider = 'razorpay' for update;
  if found then
    if p.user_id <> o.user_id or p.amount_paise <> o.total_paise
       or p.currency <> 'INR' or p.provider_order_id is null
       or (p_bind is not null and p.provider_order_id <> p_bind) then
      raise exception 'Payment binding conflict' using errcode = '22023';
    end if;
    if p.status not in ('created','authorized') then
      return jsonb_build_object('action','closed');
    end if;
    mode := 'reuse';
  elsif p_bind is null then
    insert into quickcart_internal.razorpay_claims (order_id)
      values (o.id) on conflict do nothing;
    mode := case when found then 'create' else 'recover' end;
  else
    if p_bind !~ '^order_[a-zA-Z0-9]{1,64}$'
       or p_expected_paise is distinct from o.total_paise
       or not exists (select 1 from quickcart_internal.razorpay_claims
                      where order_id = o.id) then
      raise exception 'Invalid order binding' using errcode = '22023';
    end if;
    insert into public.payments
      (order_id,user_id,idempotency_key,provider,provider_order_id,
       amount_paise,currency,status)
    values (o.id,o.user_id,'order:' || o.id::text,'razorpay',p_bind,
            o.total_paise,'INR','created') returning * into p;
    delete from quickcart_internal.razorpay_claims where order_id = o.id;
    mode := 'bound';
  end if;
  -- Keep the binding even if cancellation won during POST /orders, so a
  -- later capture can be matched. Never return checkout access in that case.
  if not open_now or clock_timestamp() >= o.placed_at + interval '15 minutes' then
    return jsonb_build_object('action','closed');
  end if;
  return jsonb_build_object('action',mode, 'receipt',o.order_number,
    'amount_paise',o.total_paise, 'provider_order_id',p.provider_order_id,
    'expires_at',o.placed_at + interval '15 minutes');
end;
$$;

revoke all on function public.prepare_payment(uuid,uuid,text,bigint)
  from public, anon, authenticated;
grant execute on function public.prepare_payment(uuid,uuid,text,bigint)
  to service_role;

-- The caller supplies provider facts fetched by the server, never client
-- pricing. Lock order first, then payment, consistently with prepare_payment.
create function public.confirm_payment(
  p_user_id uuid, p_order_id uuid,
  p_provider_order_id text, p_provider_payment_id text,
  p_amount_paise bigint, p_currency text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  o public.orders%rowtype;
  p public.payments%rowtype;
  result text;
begin
  if p_provider_payment_id is null or p_provider_payment_id !~ '^pay_[A-Za-z0-9]{1,64}$'
     or p_provider_order_id is null or p_provider_order_id !~ '^order_[A-Za-z0-9]{1,64}$' then
    raise exception 'Invalid provider identifiers' using errcode = '22023';
  end if;
  select * into o from public.orders
    where id = p_order_id and user_id = p_user_id for update;
  if not found then raise exception 'Order unavailable' using errcode = '42501'; end if;

  select * into p from public.payments
    where order_id = o.id and user_id = o.user_id
      and provider = 'razorpay' and provider_order_id = p_provider_order_id
    for update;
  if not found then raise exception 'Payment unavailable' using errcode = '42501'; end if;
  if p_amount_paise is distinct from o.total_paise or p.amount_paise <> o.total_paise
     or o.total_paise <= 0 or p_currency is distinct from 'INR' or p.currency <> 'INR' then
    raise exception 'Payment amount or currency mismatch' using errcode = '22023';
  end if;

  if p.provider_payment_id is not null and p.provider_payment_id <> p_provider_payment_id then
    raise exception 'Another payment is already bound' using errcode = '23505';
  end if;
  if p.status in ('captured','refund_pending','refunded') then
    if p.provider_payment_id is distinct from p_provider_payment_id then
      raise exception 'Inconsistent payment' using errcode = '22023';
    end if;
    return jsonb_build_object('order_id',o.id,'order_status',o.status,'payment_status',p.status);
  end if;
  if p.status not in ('created','authorized') then
    raise exception 'Unexpected payment state' using errcode = '22023';
  end if;

  -- The Phase 5 sweeper skips locked rows. Check the exact deadline again
  -- AFTER both locks, even if the sweeper has not yet run. Inline targeted
  -- expiry mirrors Phase 5's release logic and never changes a cancelled row.
  if o.status = 'pending' and clock_timestamp() >= o.placed_at + interval '15 minutes' then
    update public.orders set status = 'cancelled' where id = o.id;
    o.status := 'cancelled';
    perform 1 from public.inventory i join public.order_items oi
      on oi.variant_id = i.variant_id and oi.product_id = i.product_id
      where oi.order_id = o.id and i.store_id = o.store_id
      order by i.id for update of i;
    update public.inventory i
      set reserved_quantity = greatest(0, i.reserved_quantity - oi.quantity)
      from public.order_items oi where oi.order_id = o.id and i.store_id = o.store_id
        and oi.product_id = i.product_id and oi.variant_id = i.variant_id;
    if o.coupon_id is not null then
      update public.coupons set used_count = greatest(0,used_count-1)
        where id = o.coupon_id;
    end if;
  end if;

  if o.status = 'pending' then
    result := 'captured';
  elsif o.status = 'cancelled' then
    result := 'refund_pending';
  else
    raise exception 'Unexpected order state' using errcode = '22023';
  end if;
  -- The existing unique constraint also rejects replay on a second order.
  update public.payments set status = result, provider_payment_id = p_provider_payment_id
    where id = p.id;
  if result = 'captured' then
    update public.orders set status = 'confirmed' where id = o.id;
    o.status := 'confirmed';
  end if;
  return jsonb_build_object('order_id',o.id,'order_status',o.status,'payment_status',result);
end;
$$;

revoke all on function public.confirm_payment(uuid,uuid,text,text,bigint,text)
  from public, anon, authenticated;
grant execute on function public.confirm_payment(uuid,uuid,text,text,bigint,text)
  to service_role;
