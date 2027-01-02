-- Unite Naga product image storage: public image delivery, owner-scoped uploads.
-- Apply only to the confirmed Unite Naga Supabase project.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('unite-naga-product-images','unite-naga-product-images',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict(id) do update set
 public=true,
 file_size_limit=excluded.file_size_limit,
 allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "unite_naga_product_images_public_read" on storage.objects;
create policy "unite_naga_product_images_public_read"
on storage.objects for select to public
using(bucket_id='unite-naga-product-images');

drop policy if exists "unite_naga_product_images_shop_owner_upload" on storage.objects;
create policy "unite_naga_product_images_shop_owner_upload"
on storage.objects for insert to authenticated
with check (
 bucket_id='unite-naga-product-images'
 and coalesce((storage.foldername(name))[1],'') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
 and (storage.foldername(name))[2]=(select auth.uid())::text
 and private.unite_naga_is_shop_owner(((storage.foldername(name))[1])::uuid)
);

-- No update/delete policies are granted: each upload uses a unique object key,
-- preventing sellers from overwriting or deleting files referenced by order history.
