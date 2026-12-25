import {createClient} from "npm:@supabase/supabase-js@2.120.1"
Deno.serve(async req=>{
 const reply=(body:unknown,status=200)=>Response.json(body,{status})
 if(req.method!=="POST")return reply({},405)
 const ticket=(await req.json().catch(()=>null))?.ticket
 if(typeof ticket!=="string"||!/^[a-f0-9-]{36}$/.test(ticket))return reply({},403)
 const db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!)
 const {data:allowed}=await db.rpc("portals_begin",{ticket})
 if(!allowed)return reply({},403)
 const key=Deno.env.get("PORTALS_API_KEY")?.trim().replace(/^partners\s+/i,"")
 if(!key)return reply({error:"missing_key"},503)
 try{
 const res=await fetch("https://portal-market.com/partners/collections/attribute-floors",{headers:{Authorization:"partners "+key},redirect:"error",signal:AbortSignal.timeout(20000)})
 const data=await res.json().catch(()=>null)
 if(!res.ok)return reply({status:res.status,code:/^PARTNER_[A-Z_]+$/.test(data?.code)?data.code:null},502)
 const floors=data?.attribute_floors||{}
 const rows=new Map<string,{collection:string,model:string,price:string}>()
 function add(collection:string,model:string,raw:unknown){
  const price=String(raw)
  if(!collection||!model||!/^\d{1,12}(\.\d{1,9})?$/.test(price)||Number(price)<=0)return
  rows.set(JSON.stringify([collection,model]),{collection,model,price})
 }
 for(const [slug,group] of Object.entries(floors)){
  const g=group as {models?:Record<string,unknown>,collection_name?:string}
  for(const [name,value] of Object.entries(g?.models||{})){
   const v=value as {name?:string,floor_price?:string}
   if(Array.isArray(g.models)&&!v?.name)continue
   add(g.collection_name||slug,v?.name||name,v?.floor_price??value)
  }
 }
 // Older responses also expose a flat list of models.
 if(!rows.size&&Array.isArray(data.models)){
  for(const m of data.models)add(m.collection_name,m.name,m.floor_price)
 }
 if(!rows.size||!data.updated_at)return reply({error:"unrecognized_prices"},502)
 const {data:updated,error}=await db.rpc("portals_save",{prices:[...rows.values()],stamp:data.updated_at})
 if(error)return reply({error:"storage"},503)
 return reply({models:rows.size,updated,stamp:data.updated_at})
 }catch{return reply({error:"fetch"},502)}
})

