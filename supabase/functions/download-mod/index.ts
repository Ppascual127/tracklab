import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authorization = request.headers.get("Authorization");
  const token = authorization?.replace(/^Bearer\s+/i, "");
  if (!token) return json({ error: "Sign-in required" }, 401);

  let modId: string;
  try {
    const body = await request.json();
    modId = body?.modId;
    if (typeof modId !== "string" || !/^[0-9a-f-]{36}$/i.test(modId)) {
      return json({ error: "Invalid modId" }, 400);
    }
  } catch {
    return json({ error: "Invalid JSON body" }, 400);
  }

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) return json({ error: "Server is not configured" }, 500);

  // User-scoped client: validates the JWT and executes the RPC as that user.
  const userClient = createClient(url, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser(token);
  if (userError || !userData.user) return json({ error: "Invalid session" }, 401);

  const { data, error } = await userClient.rpc("register_mod_download", {
    target_mod_id: modId,
  });
  if (error) return json({ error: error.message }, 400);

  const record = Array.isArray(data) ? data[0] : data;
  if (!record?.archive_path) return json({ error: "Archive not found" }, 404);

  // Service role is server-only and used solely to mint the short-lived URL.
  const adminClient = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: signed, error: signedError } = await adminClient.storage
    .from("mod-archives")
    .createSignedUrl(record.archive_path, 60, { download: record.file_name || "download.zip" });

  if (signedError || !signed?.signedUrl) {
    return json({ error: "Could not create download link" }, 500);
  }

  return json({
    signed_url: signed.signedUrl,
    file_name: record.file_name || "download.zip",
    downloads: record.downloads,
  });
});