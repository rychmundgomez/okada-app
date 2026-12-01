// Edge Function: notify
// Called by two Database Webhooks (see docs/PUSH_NOTIFICATIONS.md):
//   ride_offers  INSERT  -> tells a rider about a new ride request
//   rides        UPDATE  -> tells the customer/rider about status changes
// Deploy with:  npx supabase functions deploy notify --no-verify-jwt
// Secrets:      WEBHOOK_SECRET, FIREBASE_SERVICE_ACCOUNT (the full JSON file)

import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5";

const serviceAccount = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT") ?? "{}");
const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

let cachedToken: { value: string; expires: number } | null = null;

async function getAccessToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expires > now + 60) return cachedToken.value;

  const key = await importPKCS8(serviceAccount.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(serviceAccount.client_email)
    .setSubject(serviceAccount.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const json = await res.json();
  if (!res.ok) throw new Error(`Google token error: ${JSON.stringify(json)}`);
  cachedToken = { value: json.access_token, expires: now + (json.expires_in ?? 3600) };
  return cachedToken.value;
}

async function sendToUser(
  userId: string | null | undefined,
  title: string,
  body: string,
  data: Record<string, string>,
) {
  if (!userId) return;
  const { data: rows, error } = await supabase
    .from("device_tokens")
    .select("token")
    .eq("user_id", userId);
  if (error || !rows?.length) return;

  const accessToken = await getAccessToken();
  const url = `https://fcm.googleapis.com/v1/projects/${serviceAccount.project_id}/messages:send`;

  await Promise.all(rows.map(async ({ token }) => {
    const res = await fetch(url, {
      method: "POST",
      headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body },
          data,
          android: { priority: "HIGH" },
        },
      }),
    });
    if (!res.ok) {
      const text = await res.text();
      // Token is dead (app uninstalled / reinstalled): forget it.
      if (text.includes("UNREGISTERED") || text.includes("NOT_FOUND")) {
        await supabase.from("device_tokens").delete().eq("token", token);
      } else {
        console.error("FCM error", res.status, text);
      }
    }
  }));
}

const cedi = (v: unknown) => `GH₵ ${Number(v ?? 0).toFixed(2)}`;

// deno-lint-ignore no-explicit-any
async function handle(payload: any) {
  const { type, table, record, old_record } = payload;

  if (table === "ride_offers" && type === "INSERT" && record?.status === "pending") {
    const { data: ride } = await supabase
      .from("rides")
      .select("pickup_address, dropoff_address, fare_estimate")
      .eq("id", record.ride_id)
      .maybeSingle();
    await sendToUser(
      record.rider_id,
      "New ride request",
      `${ride?.pickup_address ?? "Pickup"} to ${ride?.dropoff_address ?? "drop-off"} · ${cedi(ride?.fare_estimate)}`,
      { type: "offer", ride_id: String(record.ride_id) },
    );
    return;
  }

  if (table === "rides" && type === "UPDATE" && record?.status !== old_record?.status) {
    const data = { type: "ride_status", ride_id: String(record.id), status: String(record.status) };
    switch (record.status) {
      case "assigned":
        await sendToUser(record.customer_id, "Rider found", "A rider accepted your ride.", data);
        break;
      case "arriving":
        await sendToUser(record.customer_id, "Your rider is on the way", "Get ready at your pickup point.", data);
        break;
      case "in_progress":
        await sendToUser(record.customer_id, "Trip started", "Have a safe ride.", data);
        break;
      case "completed":
        await sendToUser(
          record.customer_id,
          "Trip complete",
          `Please pay your rider ${cedi(record.fare_final ?? record.fare_estimate)}.`,
          data,
        );
        break;
      case "no_rider_found":
        await sendToUser(record.customer_id, "No rider available", "Please try again in a few minutes.", data);
        break;
      case "cancelled": {
        const byRider = String(record.cancel_reason ?? "").toLowerCase().includes("rider");
        if (byRider) {
          await sendToUser(record.customer_id, "Ride cancelled", "Your rider cancelled the ride.", data);
        } else {
          await sendToUser(record.rider_id, "Ride cancelled", "The customer cancelled the ride.", data);
        }
        break;
      }
    }
  }
}

Deno.serve(async (req) => {
  if (req.headers.get("x-webhook-secret") !== Deno.env.get("WEBHOOK_SECRET")) {
    return new Response("unauthorized", { status: 401 });
  }
  try {
    await handle(await req.json());
    return new Response("ok");
  } catch (e) {
    console.error(e);
    // 200 so Supabase does not retry-storm; the error is in the function logs.
    return new Response("error", { status: 200 });
  }
});
