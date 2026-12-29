import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

// Sends waiting notifications to phones through Firebase. The database wakes
// it. It takes nothing from the call: it reads what's waiting for itself and
// each notification is handed out once, so an extra call does no harm.
//
// Needs the secret FIREBASE_SERVICE_ACCOUNT: the JSON key of a Firebase
// service account. Until it's set, this does nothing.

type Push = {
  title: string;
  body: string;
  link: string;
  kind: string;
  church_id: string | null;
  token: string;
};
type Account = { client_email: string; private_key: string; project_id: string };

const base64url = (data: string | ArrayBuffer) => {
  const bytes = typeof data === "string"
    ? new TextEncoder().encode(data)
    : new Uint8Array(data);
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

async function accessToken(account: Account): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }))}.${
    base64url(JSON.stringify({
      iss: account.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    }))
  }`;
  const pem = account.private_key.replace(/-----[^-]+-----|\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${base64url(signature)}`,
    }),
  });
  if (!res.ok) throw new Error(`Google sign-in failed: ${res.status}`);
  return (await res.json()).access_token;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(null, { status: 405 });
  const secret = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!secret) return Response.json({ ok: true });

  try {
    const account = JSON.parse(secret) as Account;
    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );
    let bearer = "";
    const gone: string[] = [];

    const send = async (p: Push) => {
      const res = await fetch(
        `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${bearer}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token: p.token,
              notification: { title: p.title, body: p.body },
              data: { link: p.link, church_id: p.church_id ?? "" },
              android: {
                priority: p.kind === "live" ? "HIGH" : "NORMAL",
                // Live news is no use after the service.
                ttl: p.kind === "live" ? "7200s" : "86400s",
              },
            },
          }),
        },
      );
      if (res.ok) return;
      const error = await res.text();
      // The app was removed from that phone.
      if (error.includes("UNREGISTERED")) gone.push(p.token);
      else console.error("push refused:", res.status, error.slice(0, 300));
    };

    // Up to 10,000 in one go; anything left goes with the next wake-up.
    for (let batch = 0; batch < 50; batch++) {
      // Signed in first, so a bad key never uses up what's waiting.
      if (!bearer) bearer = await accessToken(account);
      const { data, error } = await admin.rpc("claim_pushes");
      if (error) throw error;
      const pushes = (data ?? []) as Push[];
      if (pushes.length === 0) break;
      for (let i = 0; i < pushes.length; i += 50) {
        await Promise.allSettled(pushes.slice(i, i + 50).map(send));
      }
    }
    if (gone.length > 0) {
      await admin.from("device_tokens").delete().in("token", gone);
    }
    // Says nothing about who or what: this address is open to anyone.
    return Response.json({ ok: true });
  } catch (e) {
    console.error("send-push error:", e);
    return Response.json({ ok: false }, { status: 500 });
  }
});
