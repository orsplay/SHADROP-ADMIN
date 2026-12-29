import type {SupabaseClient} from "npm:@supabase/supabase-js@2.120.1"

type Media={file_id:string}
type Message={
  text?:string,caption?:string,entities?:unknown[],caption_entities?:unknown[],
  photo?:Media[],video?:Media,animation?:Media,sticker?:Media,document?:Media,
  media_group_id?:string,has_protected_content?:boolean,reply_to_message?:{text?:string}
}
const methods={text:"sendMessage",photo:"sendPhoto",sticker:"sendSticker",animation:"sendAnimation",video:"sendVideo",document:"sendDocument"}
type Post={kind:keyof typeof methods,text:string,entities?:unknown[],file?:string,image?:string,
  button?:string,style?:string,target?:string}

export function draft(msg:Message):Post|null{
  if(msg.media_group_id||msg.has_protected_content)return null
  const kind=msg.sticker?"sticker":msg.animation?"animation":msg.video?"video":
    msg.photo?.length?"photo":msg.document?"document":msg.text?"text":null
  if(!kind)return null
  if(kind==="text")return {kind,text:msg.text!,entities:msg.entities}
  const file=kind==="photo"?msg.photo!.at(-1):msg[kind]
  if(!file?.file_id)return null
  return {kind,file:file.file_id,text:msg.caption??"",entities:msg.caption_entities}
}

// Only explicit replies to a short-lived, owner-created draft prompt are imported.
export async function receivePost(db:SupabaseClient,who:number,msg:Message){
  const start=/^\/start(?:@shadrop_bot)? post_([a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12})$/i.exec(msg.text??"")
  const reply=/^SHADROP · Черновик ([a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12})\n/.exec(msg.reply_to_message?.text??"")
  if(!start&&!reply)return null
  const send=(text:string,force=false)=>Response.json({method:"sendMessage",chat_id:who,text,
    ...(force?{reply_markup:{force_reply:true,input_field_placeholder:"Сообщение для рассылки"}}:{})})
  const content=start?null:draft(msg)
  if(!start&&!content)return send("Нужен один пост без защиты от копирования. Для нескольких фото собери коллаж в админке.")
  const code=(start??reply)![1]
  const {data,error}=await db.rpc("shadrop_bot_draft",{code,chat:who,content})
  if(error)return new Response(null,{status:503})
  if(!data)return send("Ссылка уже использована или истекла. Создай новую в админке.")
  if(start)return send("SHADROP · Черновик "+code+"\nОтправь ответом на это сообщение текст, фото, видео, GIF, файл или стикер. Рассылку нужно подтвердить в админке.",true)
  return send("Черновик готов. Вернись в админку и нажми «Загрузить пост». Игрокам пока ничего не отправлено.")
}

export function delivery(post:Post,player:number,photo?:Blob){
  const {kind,text,entities,button,style,target}=post
  const fields:Record<string,unknown>={chat_id:player}
  if(button)fields.reply_markup={inline_keyboard:[[{text:button,...(style?{style}:{}),
    ...(target?{url:target}:{web_app:{url:"https://shadrop.com/"}})}]]}
  if(kind==="text")Object.assign(fields,{text,entities})
  else{
    if(kind!=="sticker"&&text)Object.assign(fields,{caption:text,caption_entities:entities})
    if(photo){
      const form=new FormData()
      for(const [k,v] of Object.entries(fields))if(v!=null)form.set(k,typeof v==="string"?v:JSON.stringify(v))
      form.set("photo",photo,"shadrop.jpg")
      return {method:methods.photo,body:form}
    }
    fields[kind]=post.file
  }
  return {method:methods[kind],body:JSON.stringify(fields)}
}

export function broadcastLoader(db:SupabaseClient){
  const cache=new Map<string,ReturnType<typeof load>>()
  async function load(code:string){
    const {data,error}=await db.rpc("shadrop_broadcast_media",{code})
    if(error||!data)return null
    const post=data as Post
    let photo:Blob|undefined
    if(post.image){
      const raw=atob(post.image),bytes=new Uint8Array(raw.length)
      for(let i=0;i<raw.length;i++)bytes[i]=raw.charCodeAt(i)
      photo=new Blob([bytes],{type:"image/jpeg"})
    }
    return (player:number)=>delivery(post,player,photo)
  }
  return async(code:string,player:number)=>{
    if(!cache.has(code))cache.set(code,load(code))
    const build=await cache.get(code)
    return build?build(player):null
  }
}
