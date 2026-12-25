-- SQL Editor, dev only. Replace the order number and choose ONE explicit step.
-- Check the returned status and applied flag before changing the pair.
-- Re-running the same step is safe. Delivery consumes the reservation and stock.
-- confirmed        -> store_accepted
-- store_accepted   -> preparing
-- preparing        -> packed
-- packed           -> rider_assigned
-- rider_assigned   -> out_for_delivery
-- out_for_delivery -> delivered
-- To test store cancellation, use a separate paid test order and 'cancelled'
-- as the destination. This queues refund review, it does not issue a refund.
select public.advance_order_status(
  (select id from public.orders where order_number = 'REPLACE_WITH_DEMO_ORDER_NUMBER'),
  'confirmed',
  'store_accepted'
) as result;
