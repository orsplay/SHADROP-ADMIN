import {createClient} from "npm:@supabase/supabase-js@2.120.1"

const db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS")||"{}").default,{auth:{persistSession:false,autoRefreshToken:false}})
const digest=async (s:string)=>new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(s)))
const ok=()=>new Response("OK")
async function login(args:Record<string,unknown>){
  const {data,error}=await db.rpc("shadrop_bot_login",args)
  if(error)throw Error("login unavailable")
  return data
}

Deno.serve(async req=>{
  const origin=req.headers.get("origin")
  if(origin==="https://shadrop.com"||origin==="https://www.shadrop.com"){
    const headers={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"content-type","Cache-Control":"no-store","Vary":"Origin"}
    if(req.method==="OPTIONS")return new Response(null,{headers})
    const proof=req.method==="POST"&&(await req.json().catch(()=>null))?.proof
    if(typeof proof!=="string"||!/^[a-f0-9]{64}$/.test(proof))return new Response(null,{headers,status:400})
    const k=btoa(String.fromCharCode(...await digest(proof))).replaceAll("+","-").replaceAll("/","_").slice(0,43)
    const session=crypto.randomUUID()+crypto.randomUUID()
    const token=Array.from(await digest(session),b=>b.toString(16).padStart(2,"0")).join("")
    const approved=await login({op:"claim",k,token})
    return Response.json(approved?{session}:{pending:true},{headers})
  }
  const secret=Deno.env.get("SHADROP_WEBHOOK_SECRET")
  if(req.method!=="POST"||!secret||req.headers.get("X-Telegram-Bot-Api-Secret-Token")!==secret)
    return new Response(null,{status:403})
  const update=await req.json().catch(()=>null)
  const cb=update?.callback_query
  const msg=cb?.message??update?.message
  const who=msg?.chat?.id
  if(msg?.chat?.type!=="private"||!Number.isSafeInteger(who))return ok()
  if(cb){
    if(cb.from?.id!==who)return ok()
    const edit=(text:string,buttons:unknown[]=[])=>Response.json({method:"editMessageText",chat_id:who,message_id:msg.message_id,text,reply_markup:{inline_keyboard:buttons}})
    if(cb.data==="logout"){
      await login({op:"logout",k:null,who})
      return edit("Вы вышли из всех браузеров, подключённых через бота.")
    }
    const match=/^approve:([\w-]{43})$/.exec(cb.data)
    if(!match)return ok()
    if(!await login({op:"confirm",k:match[1],who}))
      return Response.json({method:"answerCallbackQuery",callback_query_id:cb.id,text:"Запрос уже обработан или истёк.",show_alert:true})
    return edit("✅ Вход подтверждён\n\nВернитесь во вкладку shadrop.com. Вход выполнится автоматически.\n\nЕсли входили не вы, выйдите на сайте везде.",[[{text:"Выйти на сайте везде",callback_data:"logout"}]])
  }
  const command=/^\/start(?:@shadrop_bot)?(?:\s+(.*))?$/i.exec(msg.text??"")
  if(!command)return ok()
  const send=(text:string,button:unknown)=>Response.json({method:"sendMessage",chat_id:who,text,reply_markup:{inline_keyboard:[[button]]}})
  const k=/^web_([\w-]{43})$/.exec(command[1]||"")?.[1]
  if(k&&msg.from?.id===who){
    if(!await login({op:"start",k,who,first_name:msg.from.first_name,username:msg.from.username||null}))return ok()
    return send("Вход на shadrop.com\n\nКод вкладки: "+k.slice(0,6)+"\n\nПодтвердите вход в течение 5 минут, только если сами открыли сайт и код совпадает. Если ссылку прислали вам, не нажимайте кнопку.",{text:"Подтвердить вход",callback_data:"approve:"+k})
  }
  return send("Добро пожаловать в SHADROP!",{text:"Открыть SHADROP",web_app:{url:"https://shadrop.com/"}})
})
