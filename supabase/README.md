# Unite Naga backend foundation

This folder contains the first database design for the real marketplace backend.

## Current status

- `schema.sql` defines seller-owned shops, per-shop membership history, and shop-owned products.
- Row Level Security is enabled on every table.
- Sellers can manage their own shops and products; sellers cannot write membership status or payment identifiers from the browser.
- Customers can only read visible, available products belonging to a shop with a currently active membership.
- Each shop has its own membership record. A shop with an expired membership is excluded from the public catalogue while other paid shops belonging to the same seller remain eligible.
- A database uniqueness rule prevents multiple pending/active/past-due membership records for one shop.

**Not deployed yet.** The only Supabase project currently visible in the account is an older project and has not been confirmed for Unite Naga. Do not apply this schema there.

## Membership pricing

- First shop: ₹199 per month.
- Second shop: ₹119 per month.
- Price for a third and every later shop must be confirmed before checkout is enabled.

The trusted server must calculate the amount. Never accept the amount, membership status, or payment-provider identifiers from a browser request. Activate or renew a membership only after verifying the payment provider's signed webhook. Use the payment provider's idempotency/reference IDs to prevent duplicate charges and duplicate activations.

## Before launch

1. Create or select a dedicated Supabase project for Unite Naga.
2. Apply and verify the schema in that project.
3. Configure Supabase Auth and seller onboarding.
4. Add authenticated server endpoints for shop creation and membership checkout.
5. Integrate a payment provider and verify signed webhooks server-side.
6. Add server-side order creation that checks shop membership at the moment an order is placed.
7. Add admin-only seller/shop verification and audit logging.
8. Test that an expired shop is hidden and cannot receive new orders while another active shop under the same seller remains available.

Do not put a Supabase service-role key or payment secret in frontend code or any `NEXT_PUBLIC_` variable.
