import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

// Permanently deletes the account of whoever is signed in. The person is
// always taken from their own sign-in token, never from the request body.

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return reply(405, { error: "method" });

  try {
    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );

    const token = (req.headers.get("Authorization") ?? "")
      .replace(/^Bearer\s+/i, "");
    const { data, error: authError } = await admin.auth.getUser(token);
    if (authError || !data.user) return reply(401, { error: "signed_out" });
    const userId = data.user.id;

    const body = await req.json().catch(() => ({}));
    if (body?.confirm !== "DELETE") return reply(400, { error: "confirm" });
    const successor = typeof body.successor === "string" &&
        uuid.test(body.successor)
      ? body.successor
      : null;

    const { data: files, error } = await admin.rpc("prepare_account_deletion", {
      p_user: userId,
      p_successor: successor,
      p_delete_church: body.delete_church === true,
    });
    if (error) {
      if (error.message.includes("church_choice")) {
        return reply(409, { error: "church_choice" });
      }
      throw error;
    }

    const paths = (files ?? []) as string[];
    for (let i = 0; i < paths.length; i += 100) {
      const { error: fileError } = await admin.storage
        .from("church-clips")
        .remove(paths.slice(i, i + 100));
      // A leftover file is unreachable, so it mustn't stop the deletion.
      if (fileError) console.error("clip files not removed:", fileError);
    }

    const { error: deleteError } = await admin.auth.admin.deleteUser(userId);
    if (deleteError) throw deleteError;
    return reply(200, { deleted: true });
  } catch (e) {
    console.error("delete-account error:", e);
    return reply(500, { error: "failed" });
  }
});
