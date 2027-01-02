# Customer order tracking policy

Apply `supabase/migrations/20270102_customer_order_tracking.sql` after the seller fulfilment migration.

This grants authenticated customers read-only access to fulfilment rows belonging to their own orders. The existing seller policy remains unchanged. Customers cannot write fulfilment states or read other customers' orders.

The app groups each order's items by shop and displays each shop's own progress. If the tracking migration is not yet installed, the order history remains visible and the shop status falls back to a waiting-for-update message.
