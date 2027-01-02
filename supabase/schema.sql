-- Unite Naga: foundational seller, shop, membership, and product schema.
-- Apply only to a NEW Unite Naga Supabase project after confirming the project.
-- Do not run against the existing Supabase project until its purpose is verified.

create extension if not exists pgcrypto;

create table if not exists public.shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete restrict,
  name text not null check (char_length(trim(name)) between 2 and 100),
  category text not null check (char_length(trim(category)) between 2 and 80),
  description text,
  address text,
  latitude double precision,
  longitude double precision,
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint shops_latitude_range check (latitude is null or latitude between -90 and 90),
  constraint shops_longitude_range check (longitude is null or longitude between -180 and 180)
);

create index if not exists shops_owner_id_idx on public.shops(owner_id);

create table if not exists public.seller_accounts (
  user_id uuid primary key references auth.users(id) on delete restrict,
  display_name text not null check (char_length(trim(display_name)) between 2 and 100),
  contact_phone text,
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists seller_accounts_status_idx on public.seller_accounts(status);
alter table public.seller_accounts enable row level security;

drop policy if exists "seller_accounts_read_own" on public.seller_accounts;
create policy "seller_accounts_read_own"
on public.seller_accounts for select to authenticated
using (user_id = (select auth.uid()));

drop policy if exists "seller_accounts_apply_own" on public.seller_accounts;
create policy "seller_accounts_apply_own"
on public.seller_accounts for insert to authenticated
with check (user_id = (select auth.uid()) and status = 'pending');

revoke insert, update on public.seller_accounts from authenticated;
grant select on public.seller_accounts to authenticated;
grant insert (user_id, display_name, contact_phone) on public.seller_accounts to authenticated;
grant update (display_name, contact_phone, updated_at) on public.seller_accounts to authenticated;



create table if not exists public.shop_memberships (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete restrict,
  amount_inr integer not null check (amount_inr > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  billing_interval text not null default 'month' check (billing_interval = 'month'),
  status text not null default 'pending'
    check (status in ('pending','active','past_due','expired','cancelled')),
  current_period_start timestamptz,
  current_period_end timestamptz,
  provider text,
  provider_customer_id text,
  provider_subscription_id text,
  provider_payment_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint shop_membership_period_valid check (
    current_period_end is null or current_period_start is null
    or current_period_end > current_period_start
  )
);

create index if not exists shop_memberships_shop_id_idx on public.shop_memberships(shop_id);
create unique index if not exists shop_memberships_one_current_per_shop
  on public.shop_memberships(shop_id)
  where status in ('pending','active','past_due');
create index if not exists shop_memberships_status_period_idx
  on public.shop_memberships(status, current_period_end desc);
create unique index if not exists shop_memberships_provider_subscription_unique
  on public.shop_memberships(provider, provider_subscription_id)
  where provider_subscription_id is not null;
create unique index if not exists shop_memberships_provider_payment_unique
  on public.shop_memberships(provider, provider_payment_id)
  where provider_payment_id is not null;

create sequence if not exists public.unite_naga_product_code_seq;

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  product_code text not null unique default ('UNP-' || lpad(nextval('public.unite_naga_product_code_seq')::text, 8, '0')),
  shop_id uuid not null references public.shops(id) on delete restrict,
  name text not null check (char_length(trim(name)) between 2 and 140),
  description text,
  category text not null check (char_length(trim(category)) between 2 and 80),
  price_inr integer not null check (price_inr >= 0),
  image_url text,
  is_available boolean not null default true,
  is_visible boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists products_shop_id_idx on public.products(shop_id);
create index if not exists products_public_listing_idx
  on public.products(category, created_at desc)
  where is_visible = true and is_available = true;

alter table public.shops enable row level security;
alter table public.shop_memberships enable row level security;
alter table public.products enable row level security;

-- SECURITY DEFINER helpers prevent recursive RLS evaluation between tables.
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to anon, authenticated;

create or replace function private.unite_naga_assign_product_code()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $
begin
  if tg_op = 'INSERT' then
    new.product_code := 'UNP-' || lpad(nextval('public.unite_naga_product_code_seq')::text, 8, '0');
  elsif new.product_code is distinct from old.product_code then
    new.product_code := old.product_code;
  end if;
  return new;
end;
$;
revoke all on function private.unite_naga_assign_product_code() from public, anon, authenticated;
grant usage, select on sequence public.unite_naga_product_code_seq to authenticated;
create trigger products_assign_product_code
before insert or update on public.products
for each row execute function private.unite_naga_assign_product_code();

create or replace function private.unite_naga_is_shop_owner(p_shop_id uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as 'select exists (select 1 from public.shops s where s.id = p_shop_id and s.owner_id = auth.uid())';

create or replace function private.unite_naga_shop_is_paid(p_shop_id uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as 'select exists (select 1 from public.shops s join public.shop_memberships m on m.shop_id = s.id where s.id = p_shop_id and s.is_active = true and m.status = ''active'' and m.current_period_end > now())';

create or replace function private.unite_naga_is_approved_seller(p_user_id uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as 'select exists (select 1 from public.seller_accounts a where a.user_id = p_user_id and a.status = ''approved'')';

revoke all on function private.unite_naga_is_approved_seller(uuid) from public;
grant execute on function private.unite_naga_is_approved_seller(uuid) to authenticated;

revoke all on function private.unite_naga_is_shop_owner(uuid) from public;
revoke all on function private.unite_naga_shop_is_paid(uuid) from public;
grant execute on function private.unite_naga_is_shop_owner(uuid) to anon, authenticated;
grant execute on function private.unite_naga_shop_is_paid(uuid) to anon, authenticated;

drop policy if exists "shops_owner_or_active_public_read" on public.shops;
create policy "shops_owner_or_active_public_read"
on public.shops for select to anon, authenticated
using (private.unite_naga_is_shop_owner(id) or private.unite_naga_shop_is_paid(id));

drop policy if exists "shops_owner_insert" on public.shops;
create policy "shops_owner_insert"
on public.shops for insert
to authenticated
with check (owner_id = (select auth.uid()) and is_active = false and private.unite_naga_is_approved_seller((select auth.uid())));

drop policy if exists "shops_owner_update" on public.shops;
create policy "shops_owner_update"
on public.shops for update
to authenticated
using (owner_id = (select auth.uid()))
with check (owner_id = (select auth.uid()));

-- Membership history is private to the shop owner. Only trusted server-side code
-- using the service role should create/activate/renew membership rows.
drop policy if exists "membership_owner_read" on public.shop_memberships;
create policy "membership_owner_read"
on public.shop_memberships for select
to authenticated
using (private.unite_naga_is_shop_owner(shop_id));

-- Owners can read all their own products; public users see only active listings from paid shops.
drop policy if exists "products_public_active_shop_read" on public.products;
drop policy if exists "products_owner_read" on public.products;
drop policy if exists "products_owner_or_public_read" on public.products;
create policy "products_owner_or_public_read"
on public.products for select
to anon, authenticated
using (
  private.unite_naga_is_shop_owner(shop_id)
  or (is_visible = true and is_available = true and private.unite_naga_shop_is_paid(shop_id))
);

drop policy if exists "products_owner_insert" on public.products;
create policy "products_owner_insert"
on public.products for insert
to authenticated
with check (private.unite_naga_is_shop_owner(shop_id));

drop policy if exists "products_owner_update" on public.products;
create policy "products_owner_update"
on public.products for update
to authenticated
using (private.unite_naga_is_shop_owner(shop_id))
with check (private.unite_naga_is_shop_owner(shop_id));

drop policy if exists "products_owner_delete" on public.products;
create policy "products_owner_delete"
on public.products for delete
to authenticated
using (private.unite_naga_is_shop_owner(shop_id));

-- Important billing rule: the trusted backend must calculate the shop's price
-- and create/activate memberships only after verifying the payment provider webhook.
-- Do not accept amount_inr, status, or provider IDs from a browser request.
-- Pricing agreed so far: first shop ₹199/month; second shop ₹119/month.
-- Confirm the rate for a third and later shop before enabling checkout.


-- Explicit Data API grants. RLS above remains the row-level security boundary.
grant select on public.shops to anon, authenticated;
-- Sellers can only edit profile fields; shop activation and ownership are server-only.
revoke insert, update on public.shops from authenticated;
grant insert (owner_id, name, category, description, address, latitude, longitude) on public.shops to authenticated;
grant update (name, category, description, address, latitude, longitude, updated_at) on public.shops to authenticated;
grant select on public.shop_memberships to authenticated;
grant select on public.products to anon, authenticated;
grant insert, update, delete on public.products to authenticated;


-- Customer checkout and order tracking foundation.
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id) on delete restrict,
  order_number text not null unique,
  status text not null default 'pending_payment'
    check (status in ('pending_payment','paid','accepted','preparing','ready','out_for_delivery','completed','cancelled','payment_failed','refunded')),
  payment_status text not null default 'pending'
    check (payment_status in ('pending','authorized','captured','failed','refunded')),
  currency text not null default 'INR' check (currency = 'INR'),
  subtotal_inr integer not null check (subtotal_inr >= 0),
  delivery_fee_inr integer not null default 0 check (delivery_fee_inr >= 0),
  total_inr integer not null check (total_inr >= 0),
  delivery_latitude double precision not null check (delivery_latitude between -90 and 90),
  delivery_longitude double precision not null check (delivery_longitude between -180 and 180),
  delivery_address text,
  customer_note text,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (customer_id, idempotency_key)
);
create index if not exists orders_customer_created_idx on public.orders(customer_id, created_at desc);
create index if not exists orders_status_created_idx on public.orders(status, created_at desc);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  product_id uuid not null references public.products(id) on delete restrict,
  product_code text not null,
  shop_id uuid not null references public.shops(id) on delete restrict,
  product_name text not null,
  quantity integer not null check (quantity between 1 and 50),
  unit_price_inr integer not null check (unit_price_inr >= 0),
  line_total_inr integer not null check (line_total_inr = quantity * unit_price_inr),
  created_at timestamptz not null default now()
);
create index if not exists order_items_order_idx on public.order_items(order_id);
create index if not exists order_items_shop_idx on public.order_items(shop_id);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  customer_id uuid not null references auth.users(id) on delete restrict,
  provider text not null,
  provider_order_id text,
  provider_payment_id text,
  amount_inr integer not null check (amount_inr > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  status text not null default 'created'
    check (status in ('created','authorized','captured','failed','refunded')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists payments_provider_payment_unique
  on public.payments(provider, provider_payment_id) where provider_payment_id is not null;
create unique index if not exists payments_provider_order_unique
  on public.payments(provider, provider_order_id) where provider_order_id is not null;
create index if not exists payments_customer_idx on public.payments(customer_id, created_at desc);

alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.payments enable row level security;

create or replace function private.unite_naga_is_order_shop_owner(p_order_id uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as 'select exists(select 1 from public.order_items oi join public.shops s on s.id = oi.shop_id where oi.order_id = p_order_id and s.owner_id = auth.uid())';
revoke all on function private.unite_naga_is_order_shop_owner(uuid) from public;
grant execute on function private.unite_naga_is_order_shop_owner(uuid) to authenticated;

drop policy if exists "orders_customer_read" on public.orders;
create policy "orders_customer_read" on public.orders for select to authenticated
using (customer_id = (select auth.uid()));
drop policy if exists "orders_shop_owner_read" on public.orders;
create policy "orders_shop_owner_read" on public.orders for select to authenticated
using (private.unite_naga_is_order_shop_owner(id));
drop policy if exists "order_items_customer_read" on public.order_items;
create policy "order_items_customer_read" on public.order_items for select to authenticated
using (exists(select 1 from public.orders o where o.id = order_id and o.customer_id = (select auth.uid())));
drop policy if exists "order_items_shop_owner_read" on public.order_items;
create policy "order_items_shop_owner_read" on public.order_items for select to authenticated
using (private.unite_naga_is_shop_owner(shop_id));
drop policy if exists "payments_customer_read" on public.payments;
create policy "payments_customer_read" on public.payments for select to authenticated
using (customer_id = (select auth.uid()));

revoke all on public.orders from anon, authenticated;
revoke all on public.order_items from anon, authenticated;
revoke all on public.payments from anon, authenticated;
grant select on public.orders, public.order_items, public.payments to authenticated;

-- Admin dashboard access is granted only by a trusted administrator setting
-- app_metadata.role = 'admin' in Supabase Auth. Users cannot set their own app_metadata.
drop policy if exists "seller_accounts_read_own" on public.seller_accounts;
drop policy if exists "seller_accounts_admin_read" on public.seller_accounts;
create policy "seller_accounts_read_owner_or_admin" on public.seller_accounts for select to authenticated
using (user_id=(select auth.uid()) or ((select auth.jwt())->'app_metadata'->>'role')='admin');
drop policy if exists "seller_accounts_admin_update" on public.seller_accounts;
create policy "seller_accounts_admin_update" on public.seller_accounts for update to authenticated
using (((select auth.jwt())->'app_metadata'->>'role')='admin')
with check (((select auth.jwt())->'app_metadata'->>'role')='admin');
grant update(status, updated_at) on public.seller_accounts to authenticated;

drop policy if exists "shops_owner_or_active_public_read" on public.shops;
drop policy if exists "shops_admin_read" on public.shops;
create policy "shops_owner_public_or_admin_read" on public.shops for select to anon,authenticated
using (private.unite_naga_is_shop_owner(id) or private.unite_naga_shop_is_paid(id) or ((select auth.jwt())->'app_metadata'->>'role')='admin');
drop policy if exists "shops_owner_update" on public.shops;
drop policy if exists "shops_admin_update" on public.shops;
create policy "shops_owner_or_admin_update" on public.shops for update to authenticated
using (owner_id=(select auth.uid()) or ((select auth.jwt())->'app_metadata'->>'role')='admin')
with check (owner_id=(select auth.uid()) or ((select auth.jwt())->'app_metadata'->>'role')='admin');
grant update(is_active, updated_at) on public.shops to authenticated;

drop policy if exists "orders_customer_read" on public.orders;
drop policy if exists "orders_shop_owner_read" on public.orders;
drop policy if exists "orders_admin_read" on public.orders;
create policy "orders_customer_shop_or_admin_read" on public.orders for select to authenticated
using (customer_id=(select auth.uid()) or private.unite_naga_is_order_shop_owner(id) or ((select auth.jwt())->'app_metadata'->>'role')='admin');
drop policy if exists "order_items_customer_read" on public.order_items;
drop policy if exists "order_items_shop_owner_read" on public.order_items;
drop policy if exists "order_items_admin_read" on public.order_items;
create policy "order_items_customer_shop_or_admin_read" on public.order_items for select to authenticated
using (
 exists(select 1 from public.orders o where o.id=order_id and o.customer_id=(select auth.uid()))
 or private.unite_naga_is_shop_owner(shop_id)
 or ((select auth.jwt())->'app_metadata'->>'role')='admin'
);
drop policy if exists "payments_customer_read" on public.payments;
drop policy if exists "payments_admin_read" on public.payments;
create policy "payments_customer_or_admin_read" on public.payments for select to authenticated
using (customer_id=(select auth.uid()) or ((select auth.jwt())->'app_metadata'->>'role')='admin');

create index if not exists order_items_product_id_idx on public.order_items(product_id);
create index if not exists payments_order_id_idx on public.payments(order_id);

-- Order creation, payment verification, seller approval, and subscription activation
-- are trusted-server operations. Never accept totals, payment status, or provider IDs
-- directly from a browser request.


-- Recurring seller membership payment history and webhook idempotency.
create table if not exists public.shop_membership_payments (
  id uuid primary key default gen_random_uuid(),
  membership_id uuid not null references public.shop_memberships(id) on delete restrict,
  shop_id uuid not null references public.shops(id) on delete restrict,
  provider text not null,
  provider_payment_id text,
  amount_inr integer not null check (amount_inr > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  status text not null check (status in ('created','authorized','captured','failed','refunded')),
  period_start timestamptz,
  period_end timestamptz,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  unique(provider, provider_payment_id)
);
create index if not exists shop_membership_payments_shop_idx on public.shop_membership_payments(shop_id, created_at desc);
alter table public.shop_membership_payments enable row level security;
drop policy if exists "membership_payments_owner_or_admin_read" on public.shop_membership_payments;
create policy "membership_payments_owner_or_admin_read" on public.shop_membership_payments for select to authenticated
using (private.unite_naga_is_shop_owner(shop_id) or ((select auth.jwt())->'app_metadata'->>'role')='admin');
revoke all on public.shop_membership_payments from anon, authenticated;
grant select on public.shop_membership_payments to authenticated;

create table if not exists public.billing_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null,
  provider_event_id text not null,
  event_type text not null,
  payload jsonb not null default '{}'::jsonb,
  processing_status text not null default 'received' check (processing_status in ('received','processing','processed','failed')),
  processed_at timestamptz,
  created_at timestamptz not null default now(),
  unique(provider, provider_event_id)
);
alter table public.billing_events enable row level security;
drop policy if exists "billing_events_no_client_access" on public.billing_events;
create policy "billing_events_no_client_access" on public.billing_events for all to anon,authenticated using (false) with check (false);
revoke all on public.billing_events from anon, authenticated;

