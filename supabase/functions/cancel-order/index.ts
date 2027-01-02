import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const authorization = req.headers.get("Authorization");
  if (!url || !anonKey || !authorization?.match(/^Bearer\s+\S+/i)) {
    return json({ error: "Server configuration or sign-in is missing." }, 401);
  }

  let body: { order_id?: unknown };
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON body." }, 400);
  }

  const orderId = String(body?.order_id || "");
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(orderId)) {
    return json({ error: "A valid order ID is required." }, 400);
  }

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: userResult, error: userError } = await userClient.auth.getUser();
  if (userError || !userResult?.user) {
    return json({ error: "Please sign in before cancelling an order." }, 401);
  }

  const { data, error } = await userClient.rpc("customer_cancel_order", {
    p_order_id: orderId,
  });
  if (error) {
    const conflict = error.code === "22023";
    const missing = error.code === "P0002" || error.code === "42501";
    return json(
      { error: missing ? "Order not found or not available to this account." : conflict ? error.message : "Could not cancel this order. Please try again." },
      missing ? 404 : conflict ? 409 : 500,
    );
  }

  return json({ success: true, order: data });
});
