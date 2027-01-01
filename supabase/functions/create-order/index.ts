import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, idempotency-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const authHeader = req.headers.get("Authorization");
  if (!url || !serviceKey || !authHeader) return json({ error: "Server configuration or sign-in is missing." }, 401);

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
  const token = authHeader.replace(/^Bearer\s+/i, "");
  const { data: userResult, error: userError } = await admin.auth.getUser(token);
  const user = userResult?.user;
  if (userError || !user) return json({ error: "Please sign in before checkout." }, 401);

  let body: any;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body." }, 400); }
  const rows = Array.isArray(body?.items) ? body.items : [];
  const latitude = Number(body?.delivery_latitude);
  const longitude = Number(body?.delivery_longitude);
  const idempotencyKey = String(body?.idempotency_key || req.headers.get("idempotency-key") || "");
  if (!rows.length || rows.length > 40) return json({ error: "Your cart is empty or too large." }, 400);
  if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90 || !Number.isFinite(longitude) || longitude < -180 || longitude > 180) return json({ error: "Live delivery location is required." }, 400);
  if (idempotencyKey.length < 12 || idempotencyKey.length > 120) return json({ error: "A valid checkout reference is required." }, 400);

  const quantities = new Map<string, number>();
  for (const row of rows) {
    const id = String(row?.product_id || "");
    const qty = Number(row?.quantity);
    if (!/^[0-9a-f-]{36}$/i.test(id) || !Number.isInteger(qty) || qty < 1 || qty > 50) return json({ error: "Invalid cart item." }, 400);
    quantities.set(id, (quantities.get(id) || 0) + qty);
  }
  if ([...quantities.values()].some(q => q > 50)) return json({ error: "Maximum quantity per item is 50." }, 400);

  const { data: existing, error: existingError } = await admin.from("orders").select("id,order_number,status,total_inr").eq("customer_id", user.id).eq("idempotency_key", idempotencyKey).maybeSingle();
  if (existingError) return json({ error: "Could not verify this checkout reference. Please retry." }, 500);
  if (existing) return json({ order: existing, reused: true });

  const ids = [...quantities.keys()];
  const { data: products, error: productError } = await admin.from("products").select("id,product_code,shop_id,name,price_inr,is_available,is_visible").in("id", ids);
  if (productError || !products || products.length !== ids.length) return json({ error: "One or more products are no longer available." }, 409);
  if (products.some(p => !p.is_available || !p.is_visible)) return json({ error: "One or more products are unavailable." }, 409);

  const shopIds = [...new Set(products.map(p => p.shop_id))];
  const { data: shops, error: shopError } = await admin.from("shops").select("id,is_active").in("id", shopIds);
  if (shopError || !shops) return json({ error: "Could not verify shop availability." }, 500);
  const { data: memberships, error: membershipError } = await admin.from("shop_memberships").select("shop_id,status,current_period_end").in("shop_id", shopIds).eq("status", "active");
  if (membershipError || !memberships) return json({ error: "Could not verify shop memberships." }, 500);
  const now = Date.now();
  for (const shopId of shopIds) {
    const shop = shops.find(s => s.id === shopId);
    const paid = memberships.some(m => m.shop_id === shopId && m.current_period_end && new Date(m.current_period_end).getTime() > now);
    if (!shop?.is_active || !paid) return json({ error: "A shop in your cart is not currently accepting orders." }, 409);
  }

  const productMap = new Map(products.map(p => [p.id, p]));
  const orderItems = ids.map(id => {
    const product = productMap.get(id)!;
    const quantity = quantities.get(id)!;
    return { product_id: product.id, product_code: product.product_code, shop_id: product.shop_id, product_name: product.name, quantity, unit_price_inr: product.price_inr, line_total_inr: product.price_inr * quantity };
  });
  const subtotal = orderItems.reduce((sum, item) => sum + item.line_total_inr, 0);
  if (!Number.isSafeInteger(subtotal) || subtotal < 1 || subtotal > 10000000) return json({ error: "Order total is outside the allowed range." }, 400);
  const orderNumber = "UN-" + new Date().toISOString().slice(0,10).replaceAll("-","") + "-" + crypto.randomUUID().slice(0,8).toUpperCase();

  const { data: order, error: orderError } = await admin.from("orders").insert({
    customer_id: user.id, order_number: orderNumber, subtotal_inr: subtotal, delivery_fee_inr: 0, total_inr: subtotal,
    delivery_latitude: latitude, delivery_longitude: longitude, delivery_address: String(body?.delivery_address || "").slice(0,500) || null,
    customer_note: String(body?.customer_note || "").slice(0,500) || null, idempotency_key: idempotencyKey, status: "pending_payment", payment_status: "pending",
  }).select("id,order_number,status,total_inr").single();
  if (orderError || !order) {
    // Two rapid retries can pass the lookup together. The unique constraint on
    // (customer_id, idempotency_key) makes the second insert lose safely; return
    // the already-created order instead of showing a misleading checkout error.
    if (orderError?.code === "23505") {
      const { data: racedOrder, error: racedLookupError } = await admin
        .from("orders")
        .select("id,order_number,status,total_inr")
        .eq("customer_id", user.id)
        .eq("idempotency_key", idempotencyKey)
        .maybeSingle();
      if (!racedLookupError && racedOrder) return json({ order: racedOrder, reused: true });
    }
    return json({ error: "Could not create your order. Please retry." }, 500);
  }
  const { error: itemError } = await admin.from("order_items").insert(orderItems.map(item => ({ ...item, order_id: order.id })));
  if (itemError) {
    await admin.from("orders").delete().eq("id", order.id);
    return json({ error: "Could not save order items. Please try again." }, 500);
  }
  return json({ order, reused: false }, 201);
});