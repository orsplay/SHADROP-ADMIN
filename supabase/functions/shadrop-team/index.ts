import { createClient } from "npm:@supabase/supabase-js@2.120.1"

const headers = {
  "Access-Control-Allow-Origin": "https://orsplay.github.io",
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store"
}
const reply = (data: unknown, status=200) => Response.json(data, { headers, status })
const options = {auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}}
const url = Deno.env.get("SUPABASE_URL")!
const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}").default

Deno.serve(async req => {
  if(req.method==="OPTIONS")return new Response(null,{headers})
  if(req.method!=="POST")return reply({},405)
  const bearer=req.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1]
  if(!bearer)return reply({},401)
  try {
    const db=createClient(url,key,options)
    const {data:{user},error}=await db.auth.getUser(bearer)
    if(error||!user)return reply({},401)
    const client=createClient(url,Deno.env.get("SUPABASE_ANON_KEY")||JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")||"{}").default,
      {...options,global:{headers:{Authorization:"Bearer "+bearer}}})
    const {data:member,error:lookup}=await client.from("shadrop_staff").select("role,active").eq("user_id",user.id).maybeSingle()
    if(lookup)return reply({},503)
    if(!member?.active)return reply({},403)
    const input=await req.json().catch(()=>null)
    const op=input?.action
    if(member.role!=="owner"&&!["reply","status"].includes(op))return reply({},403)
    if(["reply","status","maintenance","block","credit","gift"].includes(op)){
      const {data,error}=await db.rpc("shadrop_admin_action",{actor_id:user.id,cmd:input})
      if(error)return reply({error:error.message==="closed"?"closed":"invalid"},400)
      return reply(data)
    }
    if(op==="stars_report"){
      const id=input.order??null
      if(id!==null&&(typeof id!=="string"||!/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/.test(id)))return reply({},400)
      const {data,error}=await db.rpc("shadrop_stars_report",{actor:user.id,order_id:id})
      if(error||!data)return reply({},error?503:404)
      if(id)return reply(data)
      const token=Deno.env.get("SHADROP_AVATAR_BOT_TOKEN")
      let balance=null
      if(token){
        try{
          const r=await fetch("https://api.telegram.org/bot"+token+"/getMyStarBalance",{method:"POST",signal:AbortSignal.timeout(4500)})
          const result=await r.json()
          if(result.ok&&Number.isSafeInteger(result.result?.amount))
            balance=result.result.amount+(result.result.nanostar_amount??0)/1e9
        }catch{ /* Keep the ledger available during Telegram outages. */ }
      }
      return reply({...data,balance})
    }
    if(op==="password"){
      if(typeof input.id!=="string"||typeof input.password!=="string"||input.password.length<15||new TextEncoder().encode(input.password).length>72)return reply({},400)
      const {data:target,error}=await db.from("shadrop_staff").select("user_id").eq("role","staff").eq("user_id",input.id).maybeSingle()
      if(error||!target)return reply({},400)
      const reset=await db.auth.admin.updateUserById(target.user_id,{password:input.password})
      if(reset.error)return reply({},422)
      const revoke=await db.from("shadrop_staff").update({valid_after:new Date().toISOString()}).eq("user_id",target.user_id)
      if(revoke.error)return reply({},503)
      return reply({ok:true})
    }
    if(input?.action==="list"){
      const {data:members,error}=await db.from("shadrop_staff").select("user_id,role,active").order("created_at")
      if(error)return reply({},503)
      const rows=[]
      for(const m of members){
        const {data,error}=await db.auth.admin.getUserById(m.user_id)
        if(error)return reply({},503)
        rows.push({...m,email:data.user.email,last:data.user.last_sign_in_at})
      }
      return reply(rows)
    }
    if(input?.action==="access" && typeof input.active==="boolean" && typeof input.id==="string"){
      const {data,error}=await db.from("shadrop_staff").update({active:input.active}).eq("user_id",input.id).eq("role","staff").select("user_id").maybeSingle()
      if(error||!data)return reply({},400)
      return reply({ok:true})
    }
    if(input?.action==="create"){
      const {email,password}=input
      if(typeof email!=="string"||email.length>254||typeof password!=="string"||password.length<15||new TextEncoder().encode(password).length>72)return reply({},400)
      const {data,error}=await db.auth.admin.createUser({email:email.trim(),password,email_confirm:true})
      if(error||!data.user)return reply({},422)
      const result=await db.from("shadrop_staff").insert({user_id:data.user.id,role:"staff",active:true})
      if(result.error){
        if(!await db.from("shadrop_staff").select('role').eq('user_id',data.user.id).maybeSingle().then(r=>r.error||r.data))await db.auth.admin.deleteUser(data.user.id)
        return reply({},503)
      }
      return reply({ok:true})
    }
    return reply({},400)
  }catch{return reply({},503)}
})
