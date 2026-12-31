# Unite Naga Admin Security Audit

Status: planning note only. No production database or Supabase configuration was changed.

## Verified current design

The shared Supabase project already uses the server-controlled JWT claim `app_metadata.role = 'admin'` in Row Level Security policies. Existing policies grant admin reads for seller accounts, shops, orders, order items, payments, and membership-payment records, plus seller-account updates and shop updates.

The frontend seller workspace checks `user.app_metadata.role === 'admin'` before showing its existing admin panel. This is a UI convenience only; database RLS remains the security boundary.

## Confirmed gaps

- Products currently have owner/public policies, but no explicit admin moderation policy.
- `shop_memberships` currently has an owner-read policy only; there is no explicit admin-read policy.
- The current admin screen is limited to seller applications and a read-only recent-order list.
- No audit-log table/policy was found in the current public schema policy inventory.
- The browser client must not be given authority to modify Auth users or assign admin claims.
- Customer account/auth details must be retrieved only through a server-side Admin API using a secret held in server environment variables. Never expose passwords, access tokens, refresh tokens, or service-role keys in the browser or admin UI.

## Initial owner identity

The owner account requested by the project owner is `unitenaga704@gmail.com`. Its Auth user ID was verified separately as `38b34a74-26be-4fbb-939d-146ddef6d6d7`.

The account is authenticated, but this audit does not claim that its admin claim has been assigned. A privileged server-side operation is required to set `app_metadata.role = 'admin'`; a client-side email comparison is not an acceptable substitute.

## Safe implementation sequence

1. Build and test against a separate development Supabase project or branch, not the shared project.
2. Add narrowly scoped admin RLS policies for product moderation and membership visibility after reviewing the exact table schema and desired actions.
3. Add an append-only admin audit log recording actor UUID, action, target type/ID, timestamp, and non-secret change summary.
4. Implement server-side admin endpoints for Auth user/profile administration. Use least privilege and never return credential material.
5. Expand the admin UI into Customers, Sellers, Shops, Products, Orders, Memberships, Settings, and Audit Log sections. Each action must be backed by server/RLS authorization.
6. Assign the owner role through Supabase's server-side Admin API, then verify access with the owner account and a normal customer/seller account.
7. Promote only after explicit production approval.

## Do not do

- Do not grant admin based only on an email address in frontend JavaScript.
- Do not store admin status in localStorage or user-editable `user_metadata`.
- Do not expose Supabase service-role credentials to the browser.
- Do not run migrations or change Auth claims on the shared Supabase project until a separate development backend is available and the owner approves the deployment plan.
