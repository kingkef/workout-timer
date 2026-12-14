import { createClient } from "npm:@supabase/supabase-js@2.120.0";

const headers = {
  "Access-Control-Allow-Origin": "https://kingkef.github.io",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store"
};
Deno.serve(async req => {
  const reply = (status: number) => Response.json({deleted:status===200},{status,headers});
  if (req.method==="OPTIONS") return new Response(null,{status:204,headers});
  if (req.method!=="POST") return reply(405);
  const token=req.headers.get("authorization")?.match(/^Bearer (.+)$/i)?.[1];
  if (!token) return reply(401);
  const body=await req.json().catch(()=>null);
  if (body?.confirm!=="DELETE") return reply(400);
  const admin=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    {auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
  const {data:{user},error}=await admin.auth.getUser(token);
  if (error || !user || user.id!==body.account) return reply(401);
  const result=await admin.auth.admin.deleteUser(user.id);
  return reply(result.error ? 500 : 200);
});
