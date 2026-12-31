import {Address,beginCell} from "npm:@ton/core@0.62.0"
import {gramConfig,gramInvoice} from "./gram.ts"
import {regionDenied} from "./region.ts"
import { createClient } from "npm:@supabase/supabase-js@2.120.1"
import {createRemoteJWKSet,jwtVerify} from "npm:jose@6"
const telegramKeys=createRemoteJWKSet(new URL("https://oauth.telegram.org/.well-known/jwks.json"))
async function webIdentity(token:string){
 if(typeof token!=="string"||token.length>16384)throw Error()
 const {payload:p}=await jwtVerify(token,telegramKeys,{
  issuer:"https://oauth.telegram.org",audience:bot,algorithms:["RS256"],
  requiredClaims:["exp","iat","sub"],maxTokenAge:"5m",clockTolerance:10
 })
 if(typeof p.id!=="number"||!Number.isSafeInteger(p.id)||p.id<=0||typeof p.name!=="string")throw Error()
 const fingerprint=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes.encode(token.split(".")[1]))),b=>b.toString(16).padStart(2,"0")).join("")
 return {tid:p.id,uname:typeof p.preferred_username==="string"?p.preferred_username:null,fname:p.name,photo:typeof p.picture==="string"&&p.picture.startsWith("https://")?p.picture:null,fingerprint}
}
const bot="8248925783"
const bytes=new TextEncoder()
const pk="e7bf03a2fa4602af4580703d88dda5bb59f32ed8b02a56c187fe7d34caed242d"
const key=crypto.subtle.importKey("raw",Uint8Array.from(pk.match(/../g)!,x=>parseInt(x,16)),"Ed25519",false,["verify"])
async function validate(raw:string){
 if(typeof raw!=="string"||raw.length>16384)throw Error()
 const params=new URLSearchParams(raw)
 if(new Set(params.keys()).size!==Array.from(params.keys()).length)throw Error()
 const signature=params.get("signature")!
 const issued=Number(params.get("auth_date"))
 const now=Date.now()/1000
 if(!Number.isSafeInteger(issued)||issued>now+60||issued<now-900||!signature)throw Error()
 params.delete("signature")
 params.delete("hash")
 params.sort()
 const data=bytes.encode(bot+":WebAppData\n"+Array.from(params,([k,v])=>k+"="+v).join("\n"))
 const sig=Uint8Array.from(atob(signature.replace(/-/g,"+").replace(/_/g,"/")),c=>c.charCodeAt(0))
 if(!await crypto.subtle.verify("Ed25519",await key,sig,data))throw Error()
 const u=JSON.parse(params.get("user")!)
 if(!Number.isSafeInteger(u.id)||u.id<=0||typeof u.first_name!=="string"||u.is_bot)throw Error()
 const fingerprint=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",data)),b=>b.toString(16).padStart(2,"0")).join("")
 const ref=params.get("start_param")
 const chat=ref && /^ref_[a-f0-9-]{36}$/.test(ref)?await taskProfile(u.id,2000):null
 const tgLevel=Number.isSafeInteger(chat?.rating?.level)?chat.rating.level:null
 const publicNft=tgLevel>=2 && u.is_premium!==true && await hasVisibleNft(u.id)
 return {tid:u.id,ref,publicNft,premium:u.is_premium===true,tgLevel,uname:u.username||null,fname:u.first_name,photo:u.photo_url?.startsWith("https://")?u.photo_url:null,fingerprint}
}
async function hasVisibleNft(pid:number){
 const token=Deno.env.get("SHADROP_AVATAR_BOT_TOKEN")
 if(!token)return false
 const data=await fetch("https://api.telegram.org/bot"+token+"/getUserGifts",{
  method:"POST",headers:{"Content-Type":"application/json"},signal:AbortSignal.timeout(2500),
  body:JSON.stringify({user_id:pid,exclude_unlimited:true,exclude_limited_upgradable:true,exclude_limited_non_upgradable:true,limit:10})
 }).then(r=>r.json()).catch(()=>null)
 return data?.ok===true && Array.isArray(data.result?.gifts) &&
  data.result.gifts.some((g:{type:string;is_saved?:boolean;gift?:{name?:string}})=>
    g.type==="unique" && g.is_saved!==false && !!g.gift?.name)
}
async function promoSubscription(pid:number){
 const token=Deno.env.get("SHADROP_AVATAR_BOT_TOKEN")
 if(!token||!Number.isSafeInteger(pid))return null
 const data=await fetch("https://api.telegram.org/bot"+token+"/getChatMember",{
  method:"POST",headers:{"Content-Type":"application/json"},
  body:JSON.stringify({chat_id:"@shadrop_news",user_id:pid}),
  signal:AbortSignal.timeout(4000)
 }).then(r=>r.ok?r.json():null).catch(()=>null)
 const member=data?.result
 if(!data?.ok||member?.user?.id!==pid)return null
 if(member.status==="restricted")return member.is_member===true
 if(["creator","administrator","member"].includes(member.status))return true
 if(["left","kicked"].includes(member.status))return false
 return null
}
async function taskProfile(pid:number,timeout:number){
 const token=Deno.env.get("SHADROP_AVATAR_BOT_TOKEN")
 if(!token)return null
 const result=await fetch("https://api.telegram.org/bot"+token+"/getChat",{
  method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({chat_id:pid}),
  signal:AbortSignal.timeout(timeout)
 }).then(r=>r.json()).catch(()=>null)
 const chat=result?.result
 return chat?.id===pid && chat.type==="private"?chat:null
}
const photoRetry=new Map<number,number>()
async function fillAvatar(db:ReturnType<typeof createClient>, user:{telegram_id:number;photo_url?:string}){
 const id=user.telegram_id
 const token=Deno.env.get("SHADROP_AVATAR_BOT_TOKEN")
 if(!token||!Number.isSafeInteger(id)||(photoRetry.get(id)||0)>Date.now())return
 if(photoRetry.size>=2000)photoRetry.delete(photoRetry.keys().next().value!)
 photoRetry.set(id,Date.now()+300000)
 const signal=AbortSignal.timeout(3500)
 const options={signal,redirect:"error" as const}
 const api="https://api.telegram.org/bot"+token+"/"
 const photos=await (await fetch(api+"getUserProfilePhotos?limit=1&user_id="+id,options)).json()
 const sizes=photos.result?.photos?.[0]
 if(!sizes?.length)return
 const size=sizes.find((s:{width:number})=>s.width>=240)||sizes[0]
 const file=await (await fetch(api+"getFile?file_id="+encodeURIComponent(size.file_id),options)).json()
 const path=file.result?.file_path
 if(!path||!/^photos\/[\w.-]+\.jpe?g$/i.test(path)||file.result.file_size>1048576)return
 const res=await fetch("https://api.telegram.org/file/bot"+token+"/"+path,options)
 if(!res.ok)return
 const bytes=new Uint8Array(await res.arrayBuffer())
 if(bytes.length>1048576||bytes[0]!==255||bytes[1]!==216)return
 const bucket=db.storage.from("player-avatars")
 const name=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(size.file_unique_id))),b=>b.toString(16).padStart(2,"0")).join("")+".jpg"
 const upload=await bucket.upload(name,bytes,{contentType:"image/jpeg"})
 if(upload.error && (upload.error as any).statusCode!=409 && upload.error.message!=="The resource already exists")return
 const photo_url=bucket.getPublicUrl(name).data.publicUrl
 await db.from("shadrop_players").update({cached_avatar_url:photo_url}).eq("telegram_id",id)
 return photo_url
}


function serverClient(){
  const secret=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS")||"{}").default
  return createClient(Deno.env.get("SUPABASE_URL")!,secret,{auth:{persistSession:false,autoRefreshToken:false}})
}

Deno.serve(async req=>{
 const source=req.headers.get("Origin")
 const origin=source==="https://shadrop.com"||source==="https://www.shadrop.com"?source:"https://orsplay.github.io"
const headers={"Access-Control-Allow-Origin":origin,"Vary":"Origin","Access-Control-Allow-Methods":"GET, POST, OPTIONS","Access-Control-Allow-Headers":"content-type, apikey","Cache-Control":"no-store"}
const reply=(body:unknown,status=200)=>Response.json(body,{status,headers})
 if(req.method==="OPTIONS")return new Response(null,{headers})
 const denied=regionDenied(req.headers.get("cf-connecting-ip"))
 if(denied===null)return reply({error:"region_unknown"},503)
 if(denied)return reply({error:"region"},451)
 if(req.method==="GET"&&new URL(req.url).searchParams.has("rates")){
  const db=serverClient()
  const {data,error}=await db.rpc("shadrop_rates")
  return error?reply({},503):reply(data)
 }
 if(req.method==="GET")return reply({allowed:true})
 if(req.method!=="POST")return reply({},405)
 let body,identity=null,session
 try{
  body=await req.json()
  if(body.init_data||body.id_token){
   identity=body.id_token?await webIdentity(body.id_token):await validate(body.init_data)
   session=crypto.randomUUID()+crypto.randomUUID()
  } else {
   session=body.session
   if(typeof session!=="string"||!/^[a-f0-9-]{72}$/.test(session))throw Error()
  }
 }catch{return reply({error:"telegram_auth"},401)}
 try{
  const db=serverClient()
  const hash=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes.encode(session))),b=>b.toString(16).padStart(2,"0")).join("")
  if(!identity&&body.cmd?.action==="gram_status"){
   const invoice=body.cmd.invoice
   if(typeof invoice!=="string"||!/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(invoice))return reply({},400)
   const {data:status,error}=await db.rpc("shadrop_gram_status",{session_key:hash,invoice})
   return error||!status?reply({},404):reply({status})
  }
  const gram=gramConfig()
  if(!identity&&body.cmd?.action==="gram_withdraw"){
   const {request,nano,rate,recipient,chain}=body.cmd
   if(!gram||chain!=="-239"||typeof recipient!=="string"||!/^0:[a-f0-9]{64}$/i.test(recipient)||
      typeof request!=="string"||!(/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/).test(request)||
      !Number.isSafeInteger(nano)||nano<100000000||!Number.isSafeInteger(rate)||rate<=0)
    return reply({error:"limit"},409)
   const target=Address.parseRaw(recipient)
   if(gram.address.equals(target))return reply({error:"self"},409)
   const memo=beginCell().storeUint(0,32).storeStringTail("SD-"+request).endCell()
   const {data,error}=await db.rpc("shadrop_gram_withdraw",{
    session_key:hash,req:request,dest:target.toRawString(),src:gram.address.toRawString(),nano_in:nano,rate_in:rate,
    address_in:target.toString({bounceable:false}),source_in:gram.address.toString({bounceable:false}),memo_hash:memo.hash().toString("base64")
   })
   if(error)return reply({error:["rate","funds","active","closed","payout unavailable"].includes(error.message)?error.message:"unavailable"},409)
   return reply(data)
  }

  if(!identity&&body.cmd?.action==="gram_invoice"){
   const tx=gram&&await gramInvoice(db,hash,body.cmd,gram)
   return tx?reply(tx):reply({error:"gram_unavailable"},409)
  }
  const terms=Deno.env.get("SHADROP_STARS_TERMS_URL")||""
  const starsReady=Deno.env.get("SHADROP_STARS_ENABLED")==="true"&&/^https:\/\/shadrop\.com\/[a-zA-Z0-9._/-]+$/.test(terms)
  if(!identity&&(body.cmd?.action==="stars_invoice"||body.cmd?.action==="nft_invoice")){
   const delivery=body.cmd.action==="nft_invoice"
   const amount=delivery?25:body.cmd.amount
   const token=Deno.env.get("SHADROP_AVATAR_BOT_TOKEN")
   if(!token||!starsReady||body.cmd.terms!==terms||(body.cmd.confirmInTelegram!==true&&body.cmd.accepted!==true)||
      !Number.isSafeInteger(amount)||amount<10||amount>10000)return reply({error:"disabled"},409)
   const {data,error}=delivery
    ?await db.rpc("shadrop_player_request",{session_hash:hash,identity_data:null,cmd:body.cmd})
    :await db.rpc("shadrop_stars",{op:"create",session_key:hash,amount})
   if(error||!data||(delivery&&(!data.id||data.fee!==25)))return reply({error:"invoice"},409)
   const payload=delivery?"gift:"+data.id:data
   const result=await fetch("https://api.telegram.org/bot"+token+"/createInvoiceLink",{
    method:"POST",headers:{"Content-Type":"application/json"},signal:AbortSignal.timeout(8000),
    body:JSON.stringify({title:"SHADROP",description:delivery
     ?"Вывод «"+String(data.name).slice(0,100)+"» на ваш аккаунт Telegram. Ручная выдача. После оплаты отменить заявку нельзя. Комиссия не пополняет баланс. Соглашение SHADROP, раздел 7."
     :"Пополнение баланса на "+amount+" ★. Подтверждая оплату, вы принимаете соглашение SHADROP (Профиль → Соглашение, раздел 7).",
     payload,currency:"XTR",provider_token:"",prices:[{label:delivery?"Вывод подарка":"Баланс SHADROP",amount}]})
   }).then(r=>r.json()).catch(()=>null)
   if(!result?.ok)return reply({error:"invoice"},503)
   return reply({url:result.result})
  }
  if(!identity&&body.cmd?.action==="task_profile"){
   const {data:state,error:authError}=await db.rpc("shadrop_player_request",{session_hash:hash,identity_data:null,cmd:{action:"state"}})
   const pid=state?.user?.telegram_id
   if(authError||!Number.isSafeInteger(pid)||state.blocked||state.maintenance)return reply({error:"closed"},409)
   const chat=await taskProfile(pid,3500)
   if(!chat)return reply({error:"profile"},503)
   const {error:checkError}=await db.rpc("shadrop_check_task_profile",{
    pid,name_ok:/(?:^|\s)@shadrop_bot(?:\s|$)/i.test([chat.first_name,chat.last_name].join(" ")),
    bio_ok:/(?:^|\s)(?:https:\/\/)?t\.me\/shadrop_bot(?:\?startapp=[\w-]+)?(?:\s|$)/i.test(chat.bio||"")
   })
   if(checkError)return reply({error:"profile"},503)
   body.cmd={action:"tasks"}
  }


  const avatarOnly=!identity&&body.cmd?.action==="avatar"
  let {data,error}=await db.rpc("shadrop_player_request",{session_hash:hash,identity_data:identity,cmd:identity||avatarOnly?{action:"state"}:body.cmd})
  if(!error&&!identity&&body.cmd?.action==="promo"&&data?.bonusError==="subscription"){
   const pid=data.user?.telegram_id
   const subscribed=await promoSubscription(pid)
   if(subscribed===true){
    const checked=await db.rpc("shadrop_finish_promo",{
     session_key:hash,verified_player:pid,verified_code:data.promoCode
    })
    data=checked.data
    error=checked.error
   }else if(subscribed===null)data.bonusError="channelUnavailable"
  }
  if(error){
   if(error.message==="expired")return reply({},401)
   if(["slow","limit","closed","ticket","catalog"].includes(error.message))return reply({error:error.message},409)
   return reply({error:"database"},503)
  }
  if(avatarOnly){
   const url=data?.user?await fillAvatar(db,data.user).catch(()=>null):null
   return reply({url:url||null})
  }
  if(data?.user){
   const user=data.user
   let cached=user.cached_avatar_url
   if(!cached && (identity || body.cmd?.action==="state")){
    cached=await fillAvatar(db,user).catch(()=>null)
   }
   if(cached)user.photo_url=cached
   delete user.cached_avatar_url
  }
  if(data?.rules&&gram&&data.user&&!data.blocked&&!data.maintenance)data.rules.gramMarket=true
  if(data?.rules&&starsReady&&data.user&&!data.blocked&&!data.maintenance)data.rules.starsTerms=terms
  return reply(identity?{...data,session}:data)
 }catch{return reply({},503)}
})
