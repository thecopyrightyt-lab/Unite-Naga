-- Allow a customer to read fulfilment progress only for their own orders.
-- Seller read policy remains in place; no customer write access is granted.
drop policy if exists "customer_read_own_shop_fulfillments" on public.order_shop_fulfillments;
create policy "customer_read_own_shop_fulfillments"
on public.order_shop_fulfillments for select to authenticated
using (
 exists (
  select 1 from public.orders o
  where o.id=order_shop_fulfillments.order_id
    and o.customer_id=(select auth.uid())
 )
);
