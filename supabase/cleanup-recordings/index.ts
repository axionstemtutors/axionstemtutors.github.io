// Deletes session audio older than 14 days, unless an admin marked it "keep". Run daily.
// Safe to call at any time: it can only remove recordings that are already due for deletion.
import { createClient } from "jsr:@supabase/supabase-js@2";

Deno.serve(async () => {
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const bucket = sb.storage.from("recordings");
  const cutoff = Date.now() - 14 * 24 * 60 * 60 * 1000;
  const folders: string[] = [];
  for (let offset = 0; ; offset += 1000) {
    const { data, error } = await bucket.list("", { limit: 1000, offset });
    if (error) return new Response(error.message, { status: 500 });
    folders.push(...data.map((f) => f.name));
    if (data.length < 1000) break;
  }
  const kept = await sb.from("sessions").select("id").eq("keep_recording", true);
  // If we cannot tell what to keep, delete nothing.
  if (kept.error) return new Response(kept.error.message, { status: 500 });
  const keep = new Set(kept.data.map((s) => s.id));
  let removed = 0;
  for (const folder of folders) {
    if (keep.has(folder)) continue;
    const { data, error } = await bucket.list(folder, { limit: 1000 });
    if (error) return new Response(error.message, { status: 500 });
    const old = data.filter((f) => Date.parse(f.created_at) < cutoff).map((f) => `${folder}/${f.name}`);
    if (!old.length) continue;
    const res = await bucket.remove(old);
    if (res.error) return new Response(res.error.message, { status: 500 });
    removed += old.length;
  }
  return new Response(JSON.stringify({ removed }), { headers: { "Content-Type": "application/json" } });
});
