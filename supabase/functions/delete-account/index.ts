// Deletes the calling user's account.
//
// 1. Verifies the caller's JWT (auth.getUser below; deploy with verify_jwt on,
//    which is the default).
// 2. Runs public.delete_my_account() AS THE CALLER, so auth.uid() resolves to
//    them. It anonymises their group memberships and removes the profile.
// 3. Deletes the auth.users row with the service role.
//
// Deploy: supabase functions deploy delete-account
// SUPABASE_URL, SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY are injected by
// the hosted platform; there is nothing to set.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) {
    return json(401, { error: "missing_token" });
  }

  const url = Deno.env.get("SUPABASE_URL")!;
  const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

  // Acts as the caller: auth.uid() sees their JWT.
  const asUser = createClient(url, anon, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });

  const { data: { user }, error: userError } = await asUser.auth.getUser();
  if (userError || !user) return json(401, { error: "invalid_token" });

  const { error: cleanupError } = await asUser.rpc("delete_my_account");
  if (cleanupError) {
    console.error("delete_my_account failed", cleanupError.message);
    return json(500, { error: "cleanup_failed" });
  }

  const admin = createClient(url, service, { auth: { persistSession: false } });
  const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
  if (deleteError) {
    console.error("deleteUser failed", deleteError.message);
    return json(500, { error: "delete_failed" });
  }

  return json(200, { deleted: true });
});
