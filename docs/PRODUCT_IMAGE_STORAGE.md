# Product image storage

Apply `supabase/migrations/20270102_product_image_storage.sql` to the confirmed Unite Naga Supabase project before enabling direct seller photo uploads.

The migration creates a public-read image bucket with a 5 MB limit and JPG, PNG, and WebP MIME allowlist. Authenticated uploads must use the path `<shop UUID>/<authenticated user UUID>/<random filename>`; the database checks that the user owns the shop. Browser clients receive no object update or delete policy, so uploaded files cannot be overwritten or removed through the client.

The seller form previews selected images, uploads the file to Supabase Storage, and saves the resulting public URL to `products.image_url`. Existing image URLs remain supported. Old images are intentionally not deleted when a product photo changes, to avoid breaking older order records or references.

After applying, test an upload as the shop owner, then confirm another account cannot upload into that shop's folder. Verify the bucket rejects unsupported MIME types and files over 5 MB.
