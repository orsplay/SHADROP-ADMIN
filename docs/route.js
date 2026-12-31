import {editPermissions} from './permissions.js?v=1'
import {journal} from './journal.js?v=daily1'
import {broadcasts} from './broadcasts.js?v=2'
import {analytics} from './analytics.js?v=2'
import {promos} from './promos.js?v=1'
import {confirmAction} from './dialogs.js?v=1'
import {economy,balances} from './economy.js?v=ui2'
import {payments,dropdown,repricePayments} from './payments.js?v=ui6'
import {overview,icon} from './overview.js?v=ui6'
import {rates,numberIn,symbols,label as currencyLabel} from './money.js?v=2'
import {loadPlayers,portrait} from './players.js?v=daily1'
import {createClient} from './supabase.js?v=2.120.1'
import {key,url} from './project.js?v=49968e0-1'
const client=createClient(url,key,{auth:{persistSession:true,storageKey:"shadrop-admin-auth-v1",autoRefreshToken:true,detectSessionInUrl:false}})
const el=id=>document.getElementById(id)

const pages={journal:'Журнал действий',broadcasts:'Рассылки',analytics:'Аналитика',promos:'Промокоды',economy:'Управление бонусами',project:'Настройки проекта',home:'Обзор',users:'Пользователи',payments:'Транзакции',gifts:'Инвентарь',support:'Поддержка',staff:'Сотрудники',settings:'Профиль',withdrawals:'Выводы',banners:'Баннеры'}
let member=null, version=0
function reset(message=''){
 clearInterval(poll)
 version++
 member=null
 delete el('players').directoryState
 document.querySelectorAll('dialog').forEach(d=>d.remove())
 el('dashboard').hidden=true
 el('login').hidden=false
 for(const id of ['my-picture','ops','players','stafflist','avatar-slot','links','who','identity','email','last','gallery','role'])el(id).replaceChildren()
 el('team').open=false
 el('staff-form').reset()
 el('login').reset()
 el('staff-form').querySelector('output').textContent=''
 el('login').querySelector('output').textContent=message
}
async function leave(message=''){
 reset(message)
 const {error}=await client.auth.signOut({scope:'local'}).catch(()=>({error:true}))
 if(error)location.reload()
}
async function membership(){
 const {data,error}=await client.from('shadrop_staff').select('role,active,user_id,permissions').eq('active',true).maybeSingle()
 if(error)throw Object.assign(Error('Ошибка связи. Обновите страницу для проверки доступа.'),{network:true})
 if(!data)throw Error('Доступ закрыт. Обратитесь к владельцу SHADROP.')
 return data
}
async function team(body){
 const {data,error}=await client.functions.invoke('shadrop-team',{body})
 if(error){
  const code=error.context?.status
  if(code===401||code===403)await leave('Войдите заново для проверки прав.')
  throw Error(code===422?'Проверьте почту и пароль. Возможно, аккаунт уже существует.':'Не удалось выполнить запрос. Обновите страницу.')
 }
 return data
}
function staffRow(item){
 const tr=el('stafflist').insertRow()
 tr.insertCell().textContent=item.email
 tr.insertCell().textContent=item.role==='owner'?'Владелец':'Сотрудник'
 const cell=tr.insertCell()
 cell.append(node('span',item.active?'Активен':'Приостановлен',item.active?'badge paid':'badge'))
 if(item.last)tr.cells[0].append(node('small','Вход · '+new Date(item.last).toLocaleString('ru')))
 if(item.role==='owner')return
 const rights=makeButton('Права',()=>editPermissions(client,item,message=>{
  if(tr.isConnected)el('status').textContent=message
 }))
 rights.className='rights'
 cell.append(rights)
 cell.append(makeButton('Сменить пароль',()=>actionForm('Сменить пароль',item.email,
  '<label>Новый пароль<input name="password" type="password" autocomplete="new-password" minlength="15" maxlength="72" required></label>',
  data=>({action:'password',id:item.user_id,password:data.password}))))
 const button=document.createElement('button')
 button.textContent=item.active?'Приостановить':'Вернуть доступ'
 button.onclick=async()=>{
  if(!await confirmAction(button.textContent+'?',item.email,button.textContent,{danger:item.active})||!button.isConnected)return
  button.disabled=true
  try{await team({action:'access',id:item.user_id,active:!item.active});await render()}
  catch(e){el('status').textContent=e.message;button.disabled=false}
 }
 cell.append(button)
}
async function render(){
 if(!member)return
 clearInterval(poll)
 const n=++version
 const expanded=el('ops').querySelector('.funds details')?.open
 const owner=member.role==='owner'
 const key=location.hash.slice(1).split('/')[0]
 const rights=member.permissions||[]
 const can=id=>owner||rights.includes(id)
 const visible=id=>owner||id==='settings'||(id==='home'?can('payments')&&can('support'):
  id==='withdrawals'?can('payments'):can(id))
 const fallback=['home','support','users','gifts','settings'].find(visible)
 const view=Object.hasOwn(pages,key)&&visible(key)?key:fallback
 el('dashboard').dataset.view=view
 el('title').textContent=pages[view]
 if(owner&&['home','analytics','staff','journal'].includes(view)){
  const staff=view==='staff'||view==='journal'
  const parent=staff?'staff':'home',child=staff?'journal':'analytics'
  const back=view===child
  const link=node('a',back?'':pages[child],back?'profile-back':'stats-link')
  link.href='#'+(back?parent:child)
  link.insertAdjacentHTML('afterbegin',icon(back?'right':staff?'clock':'chart'))
  if(back)link.setAttribute('aria-label',staff?'Вернуться к сотрудникам':'Вернуться к обзору')
  el('title')[back?'prepend':'append'](link)
 }
 const current=view==='journal'?'staff':view==='analytics'?'home':view==='withdrawals'?'payments':['project','economy','banners','promos','broadcasts'].includes(view)?'settings':view
 const captions={home:'Обзор',users:'Игроки',payments:'Операции',gifts:'Предметы',support:'Чаты',staff:'Команда'}
 el('links').innerHTML=Object.keys(captions).filter(visible).map(id=>
  '<a href="#'+id+'" '+(current===id?'aria-current="page"':'')+'>'+icon(id)+'<span>'+pages[id]+'</span><small>'+captions[id]+'</small></a>').join('')
 if(current==='settings')el('my-picture').setAttribute('aria-current','page')
 else el('my-picture').removeAttribute('aria-current')
 for(const node of document.querySelectorAll('[data-pages]'))node.hidden=!node.dataset.pages.split(' ').includes(view)
 el('team').hidden=view!=='staff'
 if(view!=='staff'){
  el('team').open=false
  el('staff-form').reset()
  el('staff-form').querySelector('output').textContent=''
 }
 el('stafflist').replaceChildren()
 el('avatar-slot').replaceChildren()
 el('gallery').replaceChildren()
 el('status').textContent=''
 const valid=()=>n===version
 el('ops').hidden=true
 el('ops').replaceChildren()
 if(['home','users','payments','gifts','withdrawals','promos','analytics'].includes(view)){
  await rates()
  if(!valid())return
  if(numberIn(1)==='—')el('status').textContent='Курс временно недоступен. Выбери другую валюту.'
 }
 await loadPlayers(client,view,valid,owner,actionForm,can)
 if(!valid())return
 try{
  if(view==='analytics'&&owner){
   const refresh=await analytics(client,el('ops'),valid)
   if(valid())poll=setInterval(refresh,30000)
  }
  if(view==='broadcasts'&&owner)await broadcasts(client,el('ops'),valid)
  if(view==='promos'&&owner)await promos(client,el('ops'),valid,actionForm)
  if(view==='economy'&&owner)await economy(client,el('ops'),valid)
  if(view==='payments')await payments(client,valid,undefined,owner?team:null)
  if(view==='support')await inbox(valid,can)
  if(view==='project'&&owner)await project(client,el('ops'),valid,dropdown)
  if(valid()&&['project','economy'].includes(view)){
   await rates()
   if(valid())showEquivalents()
  }
  if(view==='settings')await settings(owner,valid)
  if(view==='home'||view==='withdrawals'){
   await overview(client,valid,view==='withdrawals',owner?team:null)
   if(valid()&&view==='home'&&owner)balances(client,el('ops'),valid,team,expanded)
   if(valid())for(const select of el('ops').querySelectorAll('.work-heading select'))dropdown(select)
  }
 }catch{if(valid())el('status').textContent='Ошибка подключения. Повторите позже.'}
 if(n!==version)return
 if(view==='banners'){
  el('status').textContent='Опубликованные изображения'
  for(const name of ['banner-1.webp','banner-2.webp']){
   const card=document.createElement('div'),image=new Image()
   card.className='card'
   image.alt=name
   image.src='./'+name
   card.append(image,name)
   el('gallery').append(card)
  }
 }
 if(view==='staff'||view==='journal'){
  el('status').textContent='Загрузка…'
  try{
   const rows=await team({action:'list'})
   if(n!==version)return
   if(view==='journal'){
    el('status').textContent=''
    await journal(client,el('ops'),valid,rows,labels)
    return
   }
   rows.forEach(staffRow)
   el('status').textContent='Активны '+rows.filter(r=>r.active).length+' из '+rows.length
  }catch(e){if(n===version)el('status').textContent=e.message}
 }
}
async function enter(user){
  member=await membership()
  loadAvatar(member.user_id)
  const role=member.role==='owner'?'Владелец':'Сотрудник'
  el('who').textContent=user.email
  el('my-picture').replaceChildren(portrait({first_name:user.email.toUpperCase(),photo_url:user.user_metadata?.avatar_url}))
  el('role').textContent=role
  el('identity').textContent=role+' · '+user.email
  el('email').textContent=user.email
  el('last').textContent='Вход выполнен '+new Date(user.last_sign_in_at).toLocaleString('ru')
  el('login').hidden=true
  el('dashboard').hidden=false
}
el('login').onsubmit=async e=>{
 e.preventDefault()
 const form=e.target,btn=form.querySelector('button'),out=form.querySelector('output')
 btn.disabled=true
 out.textContent='Проверяем доступ…'
 try{
  const {data,error}=await client.auth.signInWithPassword({email:form.elements.email.value.trim(),password:form.elements.password.value})
  form.elements.password.value=''
  if(error){out.textContent=error.status===429?'Слишком много попыток. Попробуйте позже.':error.status===400?'Неверная почта или пароль.':'Не удалось войти. Проверьте соединение и подтверждение почты.';return}
  await enter(data.user)
  form.reset()
  await render()
 }catch(err){await leave(err.message)}
 finally{btn.disabled=false}
}
el('staff-form').onsubmit=async e=>{
 e.preventDefault()
 const form=e.target,btn=form.querySelector('button'),out=form.querySelector('output')
 const values=Object.fromEntries(new FormData(form))
 if(new TextEncoder().encode(values.password).length>72){out.textContent='Пароль превышает 72 байта.';return}
 btn.disabled=true
 try{
  await team({...values,action:'create'})
  form.reset()
  out.textContent='Аккаунт сотрудника создан'
  await render()
 }catch(err){out.textContent=err.message}
 finally{btn.disabled=false}
}
async function check(){
 const old=member
 if(!old)return
 try{
  const next=await membership()
  if(old!==member)return
  member=next
  if(old.role!==next.role||JSON.stringify(old.permissions)!==JSON.stringify(next.permissions)){
   for(const dialog of document.querySelectorAll('dialog[open]'))dialog.close()
   await render()
  }
 }catch(err){if(old===member){if(err.network)reset(err.message);else await leave(err.message)}}
}
window.onhashchange=()=>{
 for(const dialog of document.querySelectorAll('dialog[open]'))dialog.close()
 window.scrollTo(0,0)
 render()
}
el('logout').onclick=()=>leave()
const savedUnit=localStorage.getItem('sd.admin.unit')
el('unit').value=['RUB','GRAM','XTR','USD'].includes(savedUnit)?savedUnit:'XTR'
el('unit').onchange=()=>{
 localStorage.setItem('sd.admin.unit',el('unit').value)
 if(member&&['project','economy'].includes(el('dashboard').dataset.view)){
  showEquivalents()
  return
 }
 if(member&&el('dashboard').dataset.view==='payments'){
  repricePayments(el('ops'))
  return
 }
 if(member&&!['settings','project','economy','support','staff','broadcasts','journal'].includes(el('dashboard').dataset.view))render()
}
setInterval(()=>{
 if(!document.hidden)check()
},30000)
document.addEventListener('visibilitychange',()=>{if(!document.hidden)check()})
window.addEventListener('pageshow',e=>{if(e.persisted)check()})

client.auth.onAuthStateChange(event=>{
 if(event==='SIGNED_OUT'&&member)reset()
})
async function resume(){
 reset()
 const btn=el('login').querySelector('button')
 btn.disabled=true
 try{
  const {data:{session}}=await client.auth.getSession()
  if(session){
   const {data,error}=await client.auth.getUser()
   if(error)throw Error('Повторите вход.')
   await enter(data.user)
   await render()
  }
 }catch(err){reset(err.message)}
 finally{btn.disabled=false}
}
function node(tag,text,cls){
 const x=document.createElement(tag)
 if(text!=null)x.textContent=text
 if(cls)x.className=cls
 return x
}
function makeButton(text,fn){
 const b=node('button',text)
 b.type='button'; b.onclick=fn
 return b
}
function actionForm(title,subtitle,fields,prepare){
 const dlg=node('dialog',null,'action-form'),f=node('form'),controls=node('footer')
 dlg.setAttribute('aria-label',title)
 const id=crypto.randomUUID(),ok=node('button','Подтвердить','primary'),out=node('output')
 f.innerHTML=fields
 f.prepend(node('h2',title),node('p',subtitle))
 const close=makeButton('×',()=>dlg.close())
 close.className='tx-close'
 close.setAttribute('aria-label','Закрыть')
 dlg.prepend(close)
 const cancel=makeButton('Отмена',()=>dlg.close())
 controls.append(cancel,ok)
 dlg.oncancel=e=>{if(ok.disabled)e.preventDefault()}
 f.append(out,controls);dlg.append(f);document.body.append(dlg)
 dlg.onclose=()=>dlg.remove()
 dlg.showModal()
 f.onsubmit=async e=>{
  e.preventDefault()
  if(ok.disabled)return
  try{
   close.disabled=ok.disabled=cancel.disabled=true
   out.textContent=''
   const cmd=await prepare(Object.fromEntries(new FormData(f)))
   if(!cmd||!dlg.open)return
   if(cmd.action==='debit'){
    const {data,error}=await client.rpc('shadrop_owner_debit',{...cmd.args,request_key:id})
    if(error?.message==='balance_changed')throw Error('Баланс изменился. Открой профиль заново и проверь остаток.')
    if(error||!data?.ok)throw Error('Проверь историю действий перед повтором. Списание не подтверждено.')
   }else if(cmd.action==='daily_reset'){
    const {data,error}=await client.rpc('shadrop_owner_daily_case',cmd.args)
    if(error?.message==='claim_changed')throw Error('Игрок уже открыл новый кейс. Проверь таймер заново.')
    if(data?.available)throw Error('«Подарок дня» уже доступен.')
    if(error||!data?.ok)throw Error('Сброс не подтверждён. Проверь журнал действий.')
   }else if(cmd.action==='createPromo'){
    const {data,error}=await client.rpc('shadrop_owner_promos',{op:'create',payload:cmd.payload})
    if(error?.code==='23505')throw Error('Такой промокод уже существует.')
    if(error||!data?.ok)throw Error('Создание не подтверждено. Проверь условия и список кодов.')
   }else await team({...cmd,request:id})
   dlg.close()
   await render()
   el('status').textContent='Изменения сохранены'
  }catch(err){out.textContent=err.message}
  finally{close.disabled=ok.disabled=cancel.disabled=false}
 }
 return f
}
async function settings(owner,valid){
 const {data,error}=await client.from('shadrop_settings').select('maintenance,notice').single()
 if(!valid())return
 if(error)throw error
 const panel=el('ops')
 panel.hidden=false
 const box=node('section',null,'card health')
 box.append(node('span',data.maintenance?'Технический перерыв':'Приложение открыто',data.maintenance?'hold':'on'))
 if(data.maintenance)box.append(node('p',data.notice))
 if(owner)box.append(makeButton(data.maintenance?'Открыть приложение':'Начать техперерыв',()=>{
  const f=actionForm(data.maintenance?'Завершить перерыв':'Начать техперерыв','Изменение коснётся всех игроков SHADROP.',
   data.maintenance?'':'<label>Сообщение для игроков<textarea name="reason" maxlength="240" required></textarea></label>',
   v=>({action:'maintenance',enabled:!data.maintenance,reason:v.reason||data.notice}))
  if(!data.maintenance)f.elements.reason.value=data.notice
 }))
 panel.append(box)
 avatarEditor(el('avatar-slot'))
 if(owner){
  const link=node('a','Настройки проекта','project-link')
  const rewards=node('a','Управление бонусами','project-link')
  rewards.href='#economy'
  const codes=node('a','Промокоды','project-link')
  codes.href='#promos'
  const posts=node('a','Рассылки','project-link')
  posts.href='#broadcasts'
  link.href='#project';panel.prepend(link,rewards,codes,posts)
 }
}
const labels={open:'Открыта',progress:'В работе',waiting:'Ждём игрока',closed:'Закрыта'}
let filter='active',poll,chatPage=0
  async function compress(file){
    if(file.size>20971520||!file.type.startsWith("image/")||file.type.includes("svg"))throw Error();
    const image=await createImageBitmap(file);
    try{
      const canvas=document.createElement("canvas");
      for(const size of [1440,1080,800,540]){
        const ratio=Math.min(1,size/Math.max(image.width,image.height));
        canvas.width=Math.max(1,Math.round(image.width*ratio));
        canvas.height=Math.max(1,Math.round(image.height*ratio));
        canvas.getContext("2d").drawImage(image,0,0,canvas.width,canvas.height);
        const jpeg=canvas.toDataURL("image/jpeg",.82).split(",")[1];
        if(jpeg&&jpeg.length<=600000)return jpeg;
      }
      throw Error();
    }finally{image.close()}
  }

function viewPhoto(img){
 const dlg=node('dialog',null,'photo-view'),close=makeButton('×',()=>dlg.close())
 close.setAttribute('aria-label','Закрыть фото')
 dlg.append(img.cloneNode(),close)
 dlg.onclick=()=>dlg.close()
 dlg.onclose=()=>dlg.remove()
 document.body.append(dlg)
 dlg.showModal()
}
async function inbox(valid,can){
 const panel=el('ops')
 panel.hidden=false
 const id=location.hash.match(/^#support\/(\d+)$/)?.[1]
 const split=node('div',null,'split'),side=node('div',null,'dialogs'),tabs=node('div',null,'chat-heading'),list=node('div',null,'chatlist')
 const pane=node('div',null,'conversation'),top=node('div',null,'chatbar'),content=node('div',null,'subject')
 split.classList.toggle('selected',!!id)
 side.append(tabs,list)
 split.append(side,pane)
 panel.append(split)
 let busy=false,previous='',lastList=''
 const thread=node('div',null,'thread')
 const input=node('textarea'),send=node('button',null,'send'),state=node('select')
 const selector=node('select'),clip=makeButton('',()=>file.click()),file=node('input')
 selector.setAttribute('aria-label','Фильтр заявок')
 for(const [key,label] of Object.entries({active:'Активные',open:'Открытые',progress:'В работе',waiting:'Ждём игрока',closed:'Закрытые',all:'Все заявки'}))
  selector.add(new Option(label,key))
 selector.value=filter
 selector.onchange=()=>{
  filter=selector.value;chatPage=0
  if(id)location.hash='support'
  else render()
 }
 tabs.append(node('h2','Чаты'),selector)
 dropdown(selector)
 let pending=false,closed=true
 function controls(){
  input.disabled=closed
  input.readOnly=pending
  send.disabled=clip.disabled=closed||pending
 }
 controls()
 if(!id){
  const prompt=node('div',null,'pick-chat')
  prompt.innerHTML=icon('support')+'Выберите диалог для переписки'
  pane.append(prompt)
 }else{
  const back=makeButton('',()=>location.hash='support')
  back.innerHTML=icon('right');back.className='chat-back';back.setAttribute('aria-label','К чатам')
  top.append(back,content)
  for(const [key,label] of Object.entries(labels))state.add(new Option(label,key))
  state.setAttribute('aria-label','Статус обращения')
  state.disabled=!can('status')
  state.onchange=async()=>{
   if(!can('status'))return
   state.disabled=true
   try{await team({action:'status',ticket:id,status:state.value,request:crypto.randomUUID()});await update()}
   catch(e){el('status').textContent=e.message;previous=''}
   finally{state.disabled=false}
  }
  top.append(state)
  const form=node('form'),preview=node('div',null,'attachment'),error=node('span',null,'chat-error')
  let photo=null
  error.role='alert'
  input.maxLength=2000;input.placeholder='Сообщение';input.rows=1
  input.setAttribute('aria-label','Сообщение')
  const glyph=path=>'<svg width="23" height="23" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="'+path+'"/></svg>'
  clip.innerHTML=glyph('M20.5 11 12 19.5a6 6 0 0 1-8.5-8.5l8.4-8.4a4 4 0 1 1 5.7 5.7L9 16.9a2 2 0 0 1-2.8-2.8l8-8')
  clip.setAttribute('aria-label','Прикрепить фото')
  send.innerHTML=glyph('M12 20V4m-7 7 7-7 7 7')
  send.setAttribute('aria-label','Отправить')
  file.type='file';file.hidden=true;file.accept='image/*'
  function clear(){photo=null;preview.replaceChildren()}
  file.onchange=async()=>{
   const selected=file.files[0]
   if(!selected||pending||closed)return
   file.value='';pending=true;controls();error.textContent=''
   try{
    photo=await compress(selected)
    const img=node('img'),remove=makeButton('×',clear)
    img.alt='Вложение';img.src='data:image/jpeg;base64,'+photo
    remove.setAttribute('aria-label','Убрать фото')
    preview.replaceChildren(img,remove)
   }catch{error.textContent='Выберите другое фото до 20 МБ'}
   finally{pending=false;controls()}
  }
  input.onkeydown=e=>{
   if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing&&matchMedia('(pointer:fine)').matches){
    e.preventDefault();form.requestSubmit()
   }
  }
  form.hidden=!can('reply')
  form.append(clip,file,input,send)
  form.onsubmit=async e=>{
   e.preventDefault()
   if(!can('reply')||send.disabled||!photo&&!input.value.trim())return
   pending=true;controls();error.textContent=''
   try{
    await team({action:'reply',ticket:id,body:input.value.trim()||'Фото',photo,request:crypto.randomUUID()})
    input.value='';clear()
    thread.scrollTop=thread.scrollHeight
    await update()
   }catch(err){error.textContent=err.message}
   finally{pending=false;controls();input.focus()}
  }
  pane.append(top,thread,preview,error,form)
 }
 async function update(){
  if(!valid()||document.hidden||busy)return
  busy=true
  try{
   const fields='id,subject,status,telegram_id,updated_at,player_read_id,shadrop_players(first_name,username,photo_url)'
   let q=client.from('shadrop_tickets').select(fields+',shadrop_messages(body,agent,has_photo)').order('updated_at',{ascending:false})
    .order('id',{foreignTable:'shadrop_messages',ascending:false}).limit(1,{foreignTable:'shadrop_messages'})
   if(filter==='active')q=q.neq('status','closed')
   else if(filter!=='all')q=q.eq('status',filter)
   const {data,error}=await q.range(chatPage*30,chatPage*30+30)
   if(!valid())return
   if(error)throw error
   const signature=JSON.stringify(data.map(t=>[t.id,t.updated_at,t.status]))
   if(signature!==lastList){
    lastList=signature
    const scroll=list.scrollTop
    list.replaceChildren()
    for(const t of data.slice(0,30)){
     const a=node('a',null,'ticket'),p=t.shadrop_players||{},m=t.shadrop_messages?.[0]
     a.href='#support/'+t.id
     if(String(t.id)===id)a.setAttribute('aria-current','page')
     const name=p.first_name||p.username||'ID '+t.telegram_id
     const date=new Date(t.updated_at)
     const stamp=date.toDateString()===new Date().toDateString()?date.toLocaleTimeString('ru',{hour:'2-digit',minute:'2-digit'}):date.toLocaleDateString('ru',{day:'numeric',month:'short'})
     a.append(portrait(p),node('b',name),node('time',stamp),
      node('p',(m?.agent?'Вы: ':'')+(m?.body||t.subject)),node('em',labels[t.status],t.status))
     a.title='#'+t.id+' · '+t.subject
     list.append(a)
    }
    if(!data.length)list.append(node('p','Нет заявок с таким статусом'))
    if(chatPage)list.append(makeButton('Назад',()=>{chatPage--;update()}))
    if(data.length>30)list.append(makeButton('Далее',()=>{chatPage++;update()}))
    list.scrollTop=scroll
   }
   if(id){
    let t=data.find(t=>String(t.id)===id)
    if(!t){
     const result=await client.from('shadrop_tickets').select(fields).eq('id',id).maybeSingle()
     if(!valid())return
     if(result.error)throw result.error
     t=result.data
    }
    if(!t){el('status').textContent='Заявка не найдена';closed=state.disabled=true;controls();return}
    if(previous!==t.updated_at){
     const {data:messages,error}=await client.from('shadrop_messages').select('id,body,created_at,agent,has_photo').eq('ticket_id',id).order('id',{ascending:false}).limit(1000)
     if(!valid())return
     if(error)throw error
     content.replaceChildren(node('h2','#'+id+' · '+t.subject))
     const link=node(can('users')?'a':'span',(t.shadrop_players?.first_name||'Игрок')+' · '+t.telegram_id,'more')
     if(can('users'))link.href='#users/'+t.telegram_id
     content.append(link)
     state.value=t.status
     closed=t.status==='closed';controls()
     input.form.hidden=closed||!can('reply')
     const stick=thread.scrollHeight-thread.scrollTop-thread.clientHeight<70
     const existing=new Map(Array.from(thread.children,x=>[x.dataset.mid,x]))
     const ids=new Set(messages.map(m=>String(m.id)))
     for(const [key,row] of existing)if(!ids.has(key))row.remove()
     for(const m of messages.reverse()){
      if(existing.has(String(m.id)))continue
      const msg=node('div',null,m.agent?'mine':'theirs')
      msg.dataset.mid=m.id
      if(m.has_photo){
       const show=node('button','Загрузка…')
       show.onclick=async()=>{
        show.disabled=true
        try{
         const {data,error}=await client.from('shadrop_messages').select('photo').eq('id',m.id).single()
         if(error)throw error
         const img=node('img')
         img.alt='Фото к заявке'
         img.src='data:image/jpeg;base64,'+data.photo
         await img.decode()
         const stick=thread.scrollHeight-thread.scrollTop-thread.clientHeight<60
         const zoom=makeButton('',()=>viewPhoto(img))
         zoom.className='photo-open';zoom.append(img)
         show.replaceWith(zoom)
         if(stick)thread.scrollTop=thread.scrollHeight
        }catch{show.disabled=false;show.textContent='Загрузить ещё раз'}
       }
       msg.append(show)
       show.onclick()
      }
      if(!m.has_photo||m.body!=='Фото')msg.append(node('div',m.body))
      const date=new Date(m.created_at)
      const meta=node('small',date.toLocaleString('ru',{day:'numeric',month:'short',hour:'2-digit',minute:'2-digit'}))
      if(m.agent)meta.append(node('span',null,'receipt'))
      msg.append(meta)
      thread.append(msg)
     }
     if(stick)thread.scrollTop=thread.scrollHeight
     previous=t.updated_at
    }
    for(const tick of thread.querySelectorAll('.receipt')){
     const read=Number(tick.closest('[data-mid]').dataset.mid)<=t.player_read_id
     if(tick.dataset.read===String(read))continue
     tick.dataset.read=String(read)
     tick.title=read?'Прочитано игроком':'Отправлено'
     tick.setAttribute('role','img');tick.setAttribute('aria-label',tick.title)
     tick.innerHTML='<svg width="20" height="14" viewBox="0 0 20 14" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M1 7l4 4 8-9'+(read?' M10 10l1 1 8-9':'')+'"/></svg>'
    }
   }
   el('status').textContent=''
  }catch{if(valid())el('status').textContent='Не удалось загрузить переписку'}finally{busy=false}
 }
 clearInterval(poll)
 poll=setInterval(()=>{if(valid())update();else clearInterval(poll)},8000)
 await update()
}
currencySheet(el('unit'))
resume()

function setAvatar(photo){
 if(!photo?.startsWith('data:image/jpeg;base64,'))return
 const image=node('img')
 image.alt='';image.src=photo
 const avatar=node('span',null,'avatar')
 avatar.append(image)
 el('my-picture').replaceChildren(avatar)
 el('avatar-preview')?.replaceChildren(avatar.cloneNode(true))
}
async function loadAvatar(id){
 const {data}=await client.from('shadrop_staff_avatars').select('photo').eq('user_id',id).maybeSingle()
 if(member?.user_id===id)setAvatar(data?.photo)
}
function avatarEditor(panel){
 const account=member.user_id
 const editor=node('div',null,'avatar-editor'),preview=node('div'),input=node('input'),out=node('output')
 preview.id='avatar-preview'
 preview.append(el('my-picture').firstElementChild.cloneNode(true))
 input.type='file';input.accept='image/jpeg,image/png,image/webp';input.hidden=true
 const change=makeButton('Изменить фото',()=>input.click())
 input.onchange=async()=>{
  const file=input.files[0]
  if(!file)return
  input.value=''
  if(file.size>10*1024*1024||!['image/jpeg','image/png','image/webp'].includes(file.type)){
   out.textContent='Выберите JPG, PNG или WebP до 10 МБ';return
  }
  change.disabled=true;out.textContent='Сохранение…'
  try{
   const img=await createImageBitmap(file),size=Math.min(img.width,img.height)
   const canvas=node('canvas')
   canvas.width=canvas.height=224
   canvas.getContext('2d').drawImage(img,(img.width-size)/2,(img.height-size)/2,size,size,0,0,224,224)
   img.close()
   const photo=canvas.toDataURL('image/jpeg',.84)
   if(member?.user_id!==account)return
   const {error}=await client.from('shadrop_staff_avatars').upsert({user_id:account,photo})
   if(error)throw error
   if(member?.user_id===account)setAvatar(photo)
   out.textContent='Сохранено'
  }catch{out.textContent='Не удалось сохранить фото'}
  finally{change.disabled=false}
 }
 editor.append(preview,change,input,out)
 panel.prepend(editor)
}
function showEquivalents(){
 for(const input of el('ops').querySelectorAll('input[data-source-unit],.limits input[name^=gram_]')){
  const unit=input.dataset.sourceUnit||'GRAM'
  const container=input.closest('label')
  let info=container.querySelector('.fx-hint')
  if(!info){info=node('small',null,'fx-hint');container.append(info)}
  const value=currencyLabel(input.valueAsNumber,unit)
  info.textContent=unit===el('unit').value||!input.value?'':value==='—'?'Курс недоступен':'≈ '+value
 }
}
el('ops').addEventListener('input',e=>{
 if(e.target.matches('input[data-source-unit],.limits input[name^=gram_]'))showEquivalents()
})
el('ops').addEventListener('reset',()=>queueMicrotask(showEquivalents))
function currencySheet(select){
 const trigger=makeButton('',open),sheet=node('dialog'),options=node('div',null,'wc-options')
 sheet.id='currency-sheet';sheet.setAttribute('aria-label','Выбор валюты')
 const names={XTR:'Звезды',RUB:'Рубли',GRAM:'GRAM',USD:'Доллары'}

 function picture(key){
  const img=node('img')
  img.src='./'+symbols[key];img.alt=''
  return img
 }
 function paint(){
  trigger.replaceChildren(select.selectedOptions[0].textContent,picture(select.value))
  for(const b of options.children)b.setAttribute('aria-pressed',String(b.value===select.value))
 }
 async function open(){
  document.body.append(sheet)
  sheet.showModal()
  options.querySelector('[aria-pressed=true]').focus()
  for(const b of options.children)b.querySelector('b').textContent=numberIn(1,'USD',b.value)
  await rates()
  for(const b of options.children)b.querySelector('b').textContent=numberIn(1,'USD',b.value)
 }
 select.hidden=true
 const wrapper=node('div',null,'choice')
 select.before(wrapper);wrapper.append(select,trigger)
 trigger.className='choose';trigger.setAttribute('aria-label','Валюта')
 const close=makeButton('',()=>sheet.close())
 close.className='sheet-close';close.setAttribute('aria-label','Закрыть')
 sheet.append(close,node('h2','Выбор валюты'),node('p','За 1 USD'),options)
 for(const key of Object.keys(names)){
  const b=makeButton('',()=>{
   sheet.close()
   if(key!==select.value){select.value=key;select.dispatchEvent(new Event('change'))}
  })
  b.value=key
  const i=node('i');i.append(picture(key))
  b.append(i,node('span',names[key]),node('b',numberIn(1,'USD',key)),node('em'))
  options.append(b)
 }
 sheet.onclick=e=>{if(e.target===sheet&&e.clientY<sheet.getBoundingClientRect().top)sheet.close()}
 select.addEventListener('change',paint)
 paint()
}

export async function project(client,root,valid,dropdown){
 const query=()=>client.from('shadrop_project').select('*').order('revision',{ascending:false}).limit(1).single()
 const {data:cfg,error}=await query()
 if(!valid())return
 if(error||!cfg)throw error
 const form=document.createElement('form')
 form.className='project-settings'
 form.innerHTML=`<section class="card"><h2>Механики</h2><div class="switches"></div></section>
 <section class="card"><h2>Ставка в апгрейде</h2><p>В звёздах, включая стоимость подарков. Пустое поле снимает дополнительный лимит.</p>
 <div class="limits"><label>Минимум<input name="stake_min" type="number" inputmode="numeric" min="1" max="2147483647" placeholder="Без лимита"></label>
 <label>Максимум<input name="stake_max" type="number" inputmode="numeric" min="1" max="2147483647" placeholder="Без лимита"></label></div></section>
 <section class="card modes"><h2>Обработка выплат</h2><p>Правила для новых заявок. В автоматическом режиме выплаты подписывает отдельный кошелёк на ПК. Через 24 часа неотправленная заявка требует ручной проверки.</p><p data-payout-node style="overflow-wrap:anywhere">Проверяем кошелёк…</p></section>
 <section class="card"><h2>Лимиты автовыплат · GRAM</h2>
 <p>Пустое поле снимает лимит. За последние 24 часа учитываются и ручные выплаты. Сверх лимита заявка остаётся на проверке.</p>
 <div class="limits">
 <label>На заявку<input name="gram_per_request" type="number" inputmode="decimal" min="0.1" step="0.001" placeholder="Без лимита"></label>
 <label>На игрока за 24 ч<input name="gram_per_player" type="number" inputmode="decimal" min="0.1" step="0.001" placeholder="Без лимита"></label>
 <label>Всего за 24 ч<input name="gram_per_day" type="number" inputmode="decimal" min="0.1" step="0.001" placeholder="Без лимита"></label>
 </div></section>
 <footer><output role="status"></output><button type="submit">Сохранить изменения</button></footer>`
 const fields=form.elements
 client.rpc('shadrop_payout_state').then(({data})=>{
  const note=form.querySelector('[data-payout-node]')
  note.textContent=data?[data.online?'На связи':'Нет связи',data.funds==null?'Баланс неизвестен':data.funds/1e9+' GRAM',data.address].join(' · '):'Нет данных о кошельке'
 })
 for(const [key,title] of Object.entries({upgrade:'Апгрейд',gift_upgrade:'Ставки подарками',sale:'Продажа подарков',daily:'Ежедневные награды'})){
  const label=document.createElement('label'),input=document.createElement('input')
  input.type='checkbox';input.name=key;input.checked=cfg[key]
  label.append(title,input)
  form.querySelector('.switches').append(label)
 }
 for(const key of ['stake_min','stake_max','gram_per_request','gram_per_player','gram_per_day'])fields[key].value=cfg[key]??''
 for(const [key,title] of Object.entries({stars:'Stars',gram:'GRAM',usdt:'USDT',gift:'Обычные подарки',nft:'NFT'})){
  const line=document.createElement('div'),select=document.createElement('select')
  select.name=key;select.setAttribute('aria-label',title)
  select.add(new Option('Вручную','manual'))
  if(key==='gram')select.add(new Option('Автоматически','auto'))
  select.add(new Option('Отключено','off'))
  select.value=cfg[key]
  line.append(title,select)
  form.querySelector('.modes').append(line)
  dropdown(select)
 }
 const out=form.querySelector('output'),save=form.querySelector('[type=submit]')
 function sync(){
  fields.gift_upgrade.disabled=!fields.upgrade.checked
  const min=fields.stake_min.valueAsNumber,max=fields.stake_max.valueAsNumber
  fields.stake_max.setCustomValidity(min>max?'Максимум меньше минимума':'')
  out.textContent=''
 }
 form.oninput=form.onchange=sync
 sync()
 form.onsubmit=async e=>{
  e.preventDefault()
  if(save.disabled)return
  const changes={revision:cfg.revision+1}
  for(const field of form.querySelectorAll('input,select'))changes[field.name]=field.type==='checkbox'?field.checked:field.type==='number'?field.valueAsNumber||null:field.value
  if(Object.keys(changes).every(k=>k==='revision'||changes[k]===cfg[k])){out.textContent='Изменений нет';return}
  save.disabled=true
  try{
   const {error}=await client.from('shadrop_project').insert(changes)
   if(!valid())return
   if(error){out.textContent=error.code==='23505'?'Настройки уже изменились. Откройте раздел заново.':'Не удалось сохранить настройки';return}
   Object.assign(cfg,changes)
   out.textContent='Настройки сохранены'
  }catch{out.textContent='Ошибка подключения'}
  finally{save.disabled=false}
 }
 root.replaceChildren(form)
 root.hidden=false
}
