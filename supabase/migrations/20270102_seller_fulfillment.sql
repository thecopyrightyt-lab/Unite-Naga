-- Per-shop seller fulfilment. Additive only; does not touch payments/refunds/customer cancellation.
create table if not exists public.order_shop_fulfillments (
 order_id uuid not null references public.orders(id) on delete restrict,
 shop_id uuid not null references public.shops(id) on delete restrict,
 status text not null default 'paid' check(status in ('paid','accepted','preparing','ready','out_for_delivery','completed')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 primary key(order_id,shop_id)
);
create index if not exists order_shop_fulfillments_shop_status_idx on public.order_shop_fulfillments(shop_id,status,updated_at desc);
create table if not exists public.order_shop_fulfillment_events (
 id uuid primary key default gen_random_uuid(), order_id uuid not null, shop_id uuid not null,
 from_status text, to_status text not null check(to_status in ('paid','accepted','preparing','ready','out_for_delivery','completed')),
 changed_by uuid not null references auth.users(id) on delete restrict, created_at timestamptz not null default now(),
 foreign key(order_id,shop_id) references public.order_shop_fulfillments(order_id,shop_id) on delete restrict
);
create index if not exists order_shop_fulfillment_events_shop_order_idx on public.order_shop_fulfillment_events(shop_id,order_id,created_at desc);
alter table public.order_shop_fulfillments enable row level security;
alter table public.order_shop_fulfillment_events enable row level security;
drop policy if exists "seller_read_own_shop_fulfillments" on public.order_shop_fulfillments;
create policy "seller_read_own_shop_fulfillments" on public.order_shop_fulfillments for select to authenticated
using(private.unite_naga_is_shop_owner(shop_id) and exists(select 1 from public.order_items oi where oi.order_id=order_shop_fulfillments.order_id and oi.shop_id=order_shop_fulfillments.shop_id));
drop policy if exists "seller_read_own_shop_fulfillment_events" on public.order_shop_fulfillment_events;
create policy "seller_read_own_shop_fulfillment_events" on public.order_shop_fulfillment_events for select to authenticated
using(private.unite_naga_is_shop_owner(shop_id));
revoke all on public.order_shop_fulfillments from anon,authenticated;
revoke all on public.order_shop_fulfillment_events from anon,authenticated;
grant select on public.order_shop_fulfillments,public.order_shop_fulfillment_events to authenticated;

create or replace function public.seller_update_order_fulfillment(p_order_id uuid,p_shop_id uuid,p_next_status text)
returns table(order_id uuid,shop_id uuid,status text,updated_at timestamptz)
language plpgsql security definer set search_path=public,private,pg_temp as $$
declare v_current_status text; v_payment_status text; v_order_status text; v_allowed boolean:=false;
begin
 if auth.uid() is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 if p_next_status not in ('accepted','preparing','ready','out_for_delivery','completed') then raise exception 'Invalid fulfilment status.' using errcode='22023'; end if;
 if not private.unite_naga_is_shop_owner(p_shop_id) then raise exception 'You do not own this shop.' using errcode='42501'; end if;
 if not exists(select 1 from public.order_items oi where oi.order_id=p_order_id and oi.shop_id=p_shop_id) then raise exception 'This order does not contain products from your shop.' using errcode='42501'; end if;
 select o.payment_status,o.status into v_payment_status,v_order_status from public.orders o where o.id=p_order_id;
 if not found then raise exception 'Order not found.' using errcode='P0002'; end if;
 if v_payment_status<>'captured' or v_order_status in ('cancelled','payment_failed','refunded') then raise exception 'Only successfully paid, non-cancelled orders can be fulfilled.' using errcode='22023'; end if;
 insert into public.order_shop_fulfillments(order_id,shop_id,status) values(p_order_id,p_shop_id,'paid') on conflict(order_id,shop_id) do nothing;
 select f.status into v_current_status from public.order_shop_fulfillments f where f.order_id=p_order_id and f.shop_id=p_shop_id for update;
 v_allowed:=(v_current_status='paid' and p_next_status='accepted') or (v_current_status='accepted' and p_next_status='preparing') or (v_current_status='preparing' and p_next_status='ready') or (v_current_status='ready' and p_next_status='out_for_delivery') or (v_current_status='out_for_delivery' and p_next_status='completed');
 if not v_allowed then raise exception 'Invalid order transition: % → %.',v_current_status,p_next_status using errcode='22023'; end if;
 update public.order_shop_fulfillments f set status=p_next_status,updated_at=now() where f.order_id=p_order_id and f.shop_id=p_shop_id;
 insert into public.order_shop_fulfillment_events(order_id,shop_id,from_status,to_status,changed_by) values(p_order_id,p_shop_id,v_current_status,p_next_status,auth.uid());
 return query select f.order_id,f.shop_id,f.status,f.updated_at from public.order_shop_fulfillments f where f.order_id=p_order_id and f.shop_id=p_shop_id;
end; $$;
revoke all on function public.seller_update_order_fulfillment(uuid,uuid,text) from public,anon;
grant execute on function public.seller_update_order_fulfillment(uuid,uuid,text) to authenticated;
comment on table public.order_shop_fulfillments is 'Independent fulfilment status for each shop participating in a multi-shop order.';
comment on table public.order_shop_fulfillment_events is 'Append-only audit history of seller fulfilment transitions.';
