# Seller fulfilment migration

Apply `supabase/migrations/20270102_seller_fulfillment.sql` only after confirming the intended Unite Naga Supabase project and backing it up.

This adds one fulfilment record per (order, shop) pair and an append-only status history. The authenticated RPC verifies the seller owns the shop, confirms the order contains that shop's items, requires captured payment, and enforces: paid → accepted → preparing → ready → out for delivery → completed. Browser clients receive read-only access; direct writes are revoked.

The seller workspace lists only the selected shop's order items and calculates that shop's subtotal from stored order-item prices. It does not treat the full multi-shop order total as that seller's revenue.

This migration does not create orders, capture/refund payments, or implement customer cancellation. Customer cancellation must remain a separate server-side action enforcing the agreed ten-minute window and coordinating refunds where necessary.

After applying, test with two sellers: each must only see its own shop's fulfilment and must be unable to advance the other shop's status. Test every valid transition and verify skipped/reversed transitions fail.
