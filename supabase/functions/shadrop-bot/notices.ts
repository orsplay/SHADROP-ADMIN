import {broadcastLoader} from "./broadcast.ts"
import type {SupabaseClient} from "npm:@supabase/supabase-js@2.120.1"

type Notice={id:number,player:number,kind:string,broadcast?:string,amount?:number,nano?:number,gift?:string,
  wid?:number,address?:string,status?:string,units?:number,skip?:boolean}
const escape=(s:string)=>s.replaceAll("&","&amp;").replaceAll("<","&lt;").replaceAll(">","&gt;")
const gram=(nano:number)=>new Intl.NumberFormat("ru-RU",{maximumFractionDigits:9}).format(nano/1e9)+" GRAM"

export function message(n:Notice){
  const gift=escape(n.gift||"Подарок")
  function card(title:string,detail:string,page="balance-history",button="История операций",style="success"){
    return {chat_id:n.player,parse_mode:"HTML",text:"<b>"+title+"</b>\n\n"+detail,
      reply_markup:{inline_keyboard:[[{text:button,style,web_app:{url:"https://shadrop.com/?notice="+page}}]]}}
  }
  switch(n.kind){
    case "stars_in":return card("⭐ Пополнение зачислено","На баланс добавлено <b>"+n.amount+" ⭐</b>.")
    case "stars_refund":return card("↩️ Возврат выполнен","Возвращено <b>"+Math.abs(n.amount!)+" Telegram Stars</b>.")
    case "gram_in":return card("💎 Пополнение зачислено",(n.nano?"Получено <b>"+gram(n.nano)+"</b>. ":"")+"На баланс добавлено <b>"+n.amount+" ⭐</b>.")
    case "gift_in":case "nft_in":return card("🎁 Подарок получен","<b>"+gift+"</b> уже в вашем инвентаре.","inventory","Открыть инвентарь")
    case "cashback":{
      const value=n.units!<3?"меньше 0,001":new Intl.NumberFormat("ru-RU",{maximumFractionDigits:3}).format(n.units!/3000)
      return card("🪙 Кешбэк за неделю","Доступно <b>"+value+" ⭐</b>. Заберите до понедельника, 00:00 UTC.","bonuses","Открыть бонусы","primary")
    }
    case "NFT":case "GRAM":{
      const nft=n.kind==="NFT"
      const item=nft?gift:n.nano?gram(n.nano):"GRAM"
      const address=n.address?" на кошелёк <code>"+escape(n.address)+"</code>":""
      if(n.status==="paid")return nft
        ?card("🎁 Подарок отправлен","<b>"+gift+"</b> отправлен на ваш аккаунт Telegram.")
        :card("✅ Выплата отправлена","<b>"+item+"</b> отправлено"+address+".")
      if(n.status==="pending")return card("🕒 Заявка №"+n.wid+" принята","<b>"+item+"</b>"+address+". Сообщим, когда отправим.")
      return card("Заявка №"+n.wid+(n.status==="cancelled"?" отменена":" отклонена"),
        "<b>"+item+"</b>. "+(nft?"Обратитесь в поддержку по поводу комиссии.":"Резерв возвращён на баланс."),"balance-history","История операций","primary")
    }
  }
}

export async function dispatch(req:Request,db:SupabaseClient){
  const key=Deno.env.get("SHADROP_AVATAR_BOT_TOKEN")
  if(!key||req.method!=="POST")return new Response(null,{status:403})
  const token=(await req.json().catch(()=>null))?.ticket
  if(typeof token!=="string"||!/^[a-f0-9-]{36}$/.test(token))return new Response(null,{status:400})
  const {data,error}=await db.rpc("shadrop_notices",{token})
  if(error)return new Response(null,{status:503})
  const load=broadcastLoader(db)
  const players=new Set<number>()
  const report=await Promise.all((data as Notice[]).map(async n=>{
    const id=n.id
    if(n.skip)return {id,status:"skipped"}
    if(players.has(n.player))return {id,status:"retry",delay:10}
    players.add(n.player)
    try{
      const notice=n.kind==="broadcast"?null:message(n)
      const request=n.broadcast?await load(n.broadcast,n.player):notice?{method:"sendMessage",body:JSON.stringify(notice)}:null
      if(!request)return n.broadcast?{id,status:"retry",delay:30}:{id,status:"skipped"}
      const response=await fetch("https://api.telegram.org/bot"+key+"/"+request.method,{
        method:"POST",headers:typeof request.body==="string"?{"content-type":"application/json"}:undefined,
        body:request.body,signal:AbortSignal.timeout(8000)
      })
      const r=await response.json()
      if(r.ok)return {id,status:"sent"}
      if(r.error_code===429||r.error_code>=500)return {id,status:"retry",delay:r.parameters?.retry_after||30}
      return {id,status:"failed-"+response.status}
    }catch{return {id,status:"unknown"}}
  }))
  if(report.length){
    const ack=await db.rpc("shadrop_notices",{token,report})
    if(ack.error)return new Response(null,{status:503})
  }
  return new Response(null,{status:204})
}
