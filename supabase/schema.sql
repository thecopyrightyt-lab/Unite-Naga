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
create index if not exists shop_memberships_status_period_idx
  on public.shop_memberships(status, current_period_end desc);
create unique index if not exists shop_memberships_provider_subscription_unique
  on public.shop_memberships(provider, provider_subscription_id)
  where provider_subscription_id is not null;
create unique index if not exists shop_memberships_provider_payment_unique
  on public.shop_memberships(provider, provider_payment_id)
  where provider_payment_id is not null;

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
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

-- Owners can see their own shops. Customers can only see shops with a live membership.
drop policy if exists "shops_owner_or_active_public_read" on public.shops;
create policy "shops_owner_or_active_public_read"
on public.shops for select
to anon, authenticated
using (
  owner_id = (select auth.uid())
  or (
    is_active = true
    and exists (
      select 1 from public.shop_memberships m
      where m.shop_id = shops.id
        and m.status = 'active'
        and m.current_period_end > now()
    )
  )
);

drop policy if exists "shops_owner_insert" on public.shops;
create policy "shops_owner_insert"
on public.shops for insert
to authenticated
with check (owner_id = (select auth.uid()));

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
using (
  exists (
    select 1 from public.shops s
    where s.id = shop_memberships.shop_id
      and s.owner_id = (select auth.uid())
  )
);

-- Public product catalogue only exposes available items from currently paid shops.
drop policy if exists "products_public_active_shop_read" on public.products;
create policy "products_public_active_shop_read"
on public.products for select
to anon, authenticated
using (
  is_visible = true
  and is_available = true
  and exists (
    select 1
    from public.shops s
    join public.shop_memberships m on m.shop_id = s.id
    where s.id = products.shop_id
      and s.is_active = true
      and m.status = 'active'
      and m.current_period_end > now()
  )
);

-- Owners can also read all of their own products, including hidden/out-of-stock items.
drop policy if exists "products_owner_read" on public.products;
create policy "products_owner_read"
on public.products for select
to authenticated
using (
  exists (
    select 1 from public.shops s
    where s.id = products.shop_id
      and s.owner_id = (select auth.uid())
  )
);

drop policy if exists "products_owner_insert_active_membership" on public.products;
create policy "products_owner_insert_active_membership"
on public.products for insert
to authenticated
with check (
  exists (
    select 1 from public.shops s
    join public.shop_memberships m on m.shop_id = s.id
    where s.id = products.shop_id
      and s.owner_id = (select auth.uid())
      and s.is_active = true
      and m.status = 'active'
      and m.current_period_end > now()
  )
);

drop policy if exists "products_owner_update_active_membership" on public.products;
create policy "products_owner_update_active_membership"
on public.products for update
to authenticated
using (
  exists (
    select 1 from public.shops s
    join public.shop_memberships m on m.shop_id = s.id
    where s.id = products.shop_id
      and s.owner_id = (select auth.uid())
      and s.is_active = true
      and m.status = 'active'
      and m.current_period_end > now()
  )
)
with check (
  exists (
    select 1 from public.shops s
    join public.shop_memberships m on m.shop_id = s.id
    where s.id = products.shop_id
      and s.owner_id = (select auth.uid())
      and s.is_active = true
      and m.status = 'active'
      and m.current_period_end > now()
  )
);

drop policy if exists "products_owner_delete_active_membership" on public.products;
create policy "products_owner_delete_active_membership"
on public.products for delete
to authenticated
using (
  exists (
    select 1 from public.shops s
    join public.shop_memberships m on m.shop_id = s.id
    where s.id = products.shop_id
      and s.owner_id = (select auth.uid())
      and s.is_active = true
      and m.status = 'active'
      and m.current_period_end > now()
  )
);

-- Important billing rule: the trusted backend must calculate the shop's price
-- and create/activate memberships only after verifying the payment provider webhook.
-- Do not accept amount_inr, status, or provider IDs from a browser request.
-- Pricing agreed so far: first shop ₹199/month; second shop ₹119/month.
-- Confirm the rate for a third and later shop before enabling checkout.
