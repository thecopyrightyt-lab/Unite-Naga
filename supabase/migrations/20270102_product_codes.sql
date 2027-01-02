-- Stable, database-generated human-readable product IDs.
-- Existing product UUIDs remain unchanged; order items keep a product-code snapshot.
create sequence if not exists public.unite_naga_product_code_seq;

alter table public.products
  add column if not exists product_code text;

with numbered as (
  select id, row_number() over (order by created_at, id) as n
  from public.products
  where product_code is null
)
update public.products p
set product_code = 'UNP-' || lpad(numbered.n::text, 8, '0')
from numbered
where p.id = numbered.id;

select setval(
  'public.unite_naga_product_code_seq',
  coalesce((select max(substring(product_code from 5)::bigint) from public.products), 0) + 1,
  false
);

alter table public.products
  alter column product_code set not null,
  alter column product_code set default ('UNP-' || lpad(nextval('public.unite_naga_product_code_seq')::text, 8, '0'));

create unique index if not exists products_product_code_unique
  on public.products(product_code);

create or replace function private.unite_naga_assign_product_code()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    new.product_code := 'UNP-' || lpad(nextval('public.unite_naga_product_code_seq')::text, 8, '0');
  elsif new.product_code is distinct from old.product_code then
    new.product_code := old.product_code;
  end if;
  return new;
end;
$$;

revoke all on function private.unite_naga_assign_product_code() from public, anon, authenticated;
grant usage, select on sequence public.unite_naga_product_code_seq to authenticated;

drop trigger if exists products_assign_product_code on public.products;
create trigger products_assign_product_code
before insert or update on public.products
for each row execute function private.unite_naga_assign_product_code();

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
  on public.order_items(product_code);
