-- Atomic customer cancellation for unpaid orders.
-- The database row lock and timestamp check are authoritative; browser timers are only UI hints.
create or replace function public.customer_cancel_order(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order public.orders%rowtype;
  v_updated_at timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Sign in is required.' using errcode = '28000';
  end if;

  select *
    into v_order
    from public.orders
   where id = p_order_id
     and customer_id = auth.uid()
   for update;

  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  if v_order.status <> 'pending_payment' or v_order.payment_status <> 'pending' then
    raise exception 'Only unpaid pending orders can be cancelled.' using errcode = '22023';
  end if;

  if now() >= v_order.created_at + interval '10 minutes' then
    raise exception 'The 10-minute cancellation window has ended.' using errcode = '22023';
  end if;

  update public.orders
     set status = 'cancelled',
         updated_at = now()
   where id = v_order.id
   returning updated_at into v_updated_at;

  return jsonb_build_object(
    'order_id', v_order.id,
    'status', 'cancelled',
    'updated_at', v_updated_at
  );
end;
$$;

revoke all on function public.customer_cancel_order(uuid) from public, anon;
grant execute on function public.customer_cancel_order(uuid) to authenticated;

comment on function public.customer_cancel_order(uuid) is
  'Atomically cancels only the authenticated customer own unpaid pending order within ten minutes of creation.';
