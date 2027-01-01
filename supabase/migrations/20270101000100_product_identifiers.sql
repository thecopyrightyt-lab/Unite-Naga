-- Assign every marketplace product a permanent, human-readable identifier.
create sequence if not exists public.unite_naga_product_code_seq;

alter table public.products
  add column if not exists product_code text;

update public.products
set product_code = 'UNP-' || lpad(nextval('public.unite_naga_product_code_seq')::text, 8, '0')
where product_code is null;

alter table public.products
  alter column product_code set default ('UNP-' || lpad(nextval('public.unite_naga_product_code_seq')::text, 8, '0')),
  alter column product_code set not null;

create unique index if not exists products_product_code_key
  on public.products (product_code);

grant usage, select on sequence public.unite_naga_product_code_seq to authenticated, service_role;

create or replace function public.unite_naga_preserve_product_code()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if new.product_code is distinct from old.product_code then
    raise exception 'Product ID is permanent and cannot be changed';
  end if;
  return new;
end;
$$;

drop trigger if exists products_preserve_product_code on public.products;
create trigger products_preserve_product_code
before update of product_code on public.products
for each row execute function public.unite_naga_preserve_product_code();

-- Store the product identifier as an order-time snapshot for receipts/history.
alter table public.order_items
  add column if not exists product_code text;

update public.order_items oi
set product_code = p.product_code
from public.products p
where p.id = oi.product_id
  and oi.product_code is null;

alter table public.order_items
  alter column product_code set not null;

create index if not exists order_items_product_code_idx
  on public.order_items (product_code);
