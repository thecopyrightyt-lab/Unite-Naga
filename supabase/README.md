# Unite Naga backend foundation

## Database deployment

A dedicated Supabase project for Unite Naga has been created in the Team Zero organization in the Mumbai region (`ap-south-1`).

- Project ref: `ivyqmjslacrowinlsfhy`
- API URL: `https://ivyqmjslacrowinlsfhy.supabase.co`
- The database currently contains `seller_accounts`, `shops`, `shop_memberships`, `shop_membership_payments`, `billing_events`, `products`, `orders`, `order_items`, and `payments`.
- Row Level Security is enabled on all seven tables; security advisor currently reports no findings.

The frontend may use the Supabase **publishable** key. Never put a service-role key or payment secret in frontend code.

## Security model currently deployed

- Seller applications begin in `pending` status. Only trusted server-side/admin operations can approve or suspend a seller.
- Only approved sellers can create shops.
- Sellers can edit shop profile fields but cannot change `owner_id` or self-activate a shop.
- Shop membership history is private to its owner. The browser cannot create or activate memberships or write payment-provider IDs.
- A unique partial index prevents multiple pending/active/past-due membership records for one shop.
- Products belong to one shop. Owners can manage their own products; public catalogue reads expose only visible, available products from independently paid and active shops.
- Security-definer helper functions avoid recursive RLS evaluation between shops and membership records.

## Membership pricing

- First shop: ₹199 per month.
- Second shop: ₹119 per month.
- Price for a third and every later shop must be confirmed before checkout is enabled.

The trusted server must calculate the amount. Never accept the amount, membership status, or payment-provider identifiers from a browser request. Activate or renew a membership only after verifying the payment provider's signed webhook. Use provider idempotency/reference IDs to prevent duplicate charges and duplicate activations.

## Remaining implementation

1. Configure Google OAuth and SMS delivery in Supabase Auth before enabling those sign-in methods in production.
2. Configure Google OAuth credentials and an SMS provider in Supabase Auth; the frontend buttons are wired, but provider settings are not yet configured or verified.
3. Add trusted server endpoints/admin tooling for seller approval and shop activation.
4. Select and integrate the marketplace payment provider; implement checkout, signed webhooks, renewal, and payment history.
5. Finish browser testing of seller sign-in, application, shop registration, and product CRUD with real provider credentials.
6. Add server-side order creation that checks shop membership at the moment an order is placed.
7. Add delivery tracking, customer account flows, and admin audit logging.
8. Test that an expired shop is hidden and cannot receive new orders while another active shop under the same seller remains available.

Do not put a Supabase service-role key or payment secret in frontend code or any public environment variable.
