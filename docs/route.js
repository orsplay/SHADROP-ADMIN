import {loadPlayers} from './players.js?v=sale5'
import {createClient} from './supabase.js?v=2.120.1'
import {key,url} from './project.js?v=49968e0-1'
const client=createClient(url,key,{auth:{persistSession:true,storageKey:"shadrop-admin-auth-v1",autoRefreshToken:true,detectSessionInUrl:false}})
const el=id=>document.getElementById(id)

const pages={
 home:['Обзор','M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z'],
 users:['Пользователи','M15 21v-2a6 6 0 0 0-12 0v2 M9 3a4 4 0 1 0 .1 0 M16 4q6 3 0 7 M17 14q5 1 5 7'],
 payments:['Транзакции','M3 7h18l-5-5 M21 17H3l5 5'],
 gifts:['Подарки','M3 8h18v5H3z M5 13v8h14v-8 M12 8v13 M12 8Q1 8 6 3Q10 1 12 8Q23 8 18 3Q14 1 12 8'],
 banners:['Баннеры','M3 4h18v16H3z M3 17l5-5 4 4 4-6 5 7 M8 8h1'],
 support:['Поддержка','M3 4h18v13H9l-6 4z M7 9h10M7 13h6'],
 staff:['Сотрудники','M12 2 3 6v6q0 6 9 10 9-4 9-10V6z M8 12l3 3 5-6'],
 settings:['Настройки','M3 7h5m5 0h8M3 17h9m5 0h4 M8 7a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0 M12 17a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0']
}
function icon(k){return '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="'+pages[k][1]+'"/></svg>'}
let member=null, version=0
function reset(message=''){
 version++
 member=null
 document.querySelectorAll('dialog').forEach(d=>d.remove())
 el('dashboard').hidden=true
 el('login').hidden=false
 for(const id of ['ops','players','stafflist','links','who','identity','email','last','gallery','role'])el(id).replaceChildren()
 el('team').open=false
 el('staff').reset()
 el('login').reset()
 el('staff').querySelector('output').textContent=''
 el('login').querySelector('output').textContent=message
}
async function leave(message=''){
 reset(message)
 const {error}=await client.auth.signOut({scope:'local'}).catch(()=>({error:true}))
 if(error)location.reload()
}
async function membership(){
 const {data,error}=await client.from('shadrop_staff').select('role,active,user_id').eq('active',true).maybeSingle()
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
 cell.textContent=item.active?'Активен':'Приостановлен'
 if(item.last)tr.cells[0].append(node('small','Вход · '+new Date(item.last).toLocaleString('ru')))
 if(item.role==='owner')return
 cell.append(makeButton('Сменить пароль',()=>actionForm('Сменить пароль',item.email,
  '<label>Новый пароль<input name="password" type="password" autocomplete="new-password" minlength="15" maxlength="72" required></label>',
  data=>({action:'password',id:item.user_id,password:data.password}))))
 const button=document.createElement('button')
 button.textContent=item.active?'Приостановить':'Вернуть доступ'
 button.onclick=async()=>{
  if(!confirm(button.textContent+' для '+item.email+'?'))return
  button.disabled=true
  try{await team({action:'access',id:item.user_id,active:!item.active});await render()}
  catch(e){el('status').textContent=e.message;button.disabled=false}
 }
 cell.append(button)
}
async function render(){
 if(!member)return
 const n=++version
 const owner=member.role==='owner'
 const key=location.hash.slice(1).split('/')[0]
 const view=Object.hasOwn(pages,key)&&(owner||key!=='staff')?key:'home'
 el('title').textContent=pages[view][0]
 el('links').innerHTML=Object.entries(pages).filter(([id])=>owner||id!=='staff').map(([id,[label]])=>
 (id==='home'?'<small>Навигация</small>':id===(owner?'staff':'settings')?'<small>Управление</small>':'')+
 '<a href="#'+id+'" '+(view===id?'aria-current="page"':'')+'>'+icon(id)+label+'</a>').join('')
 for(const node of document.querySelectorAll('[data-pages]'))node.hidden=!node.dataset.pages.split(' ').includes(view)
 el('team').hidden=view!=='staff'
 if(view!=='staff'){
  el('team').open=false
  el('staff').reset()
  el('staff').querySelector('output').textContent=''
 }
 el('stafflist').replaceChildren()
 el('gallery').replaceChildren()
 el('status').textContent='Доступ подтверждён'
 const valid=()=>n===version
 el('ops').hidden=true
 el('ops').replaceChildren()
 await loadPlayers(client,view,valid,owner,actionForm)
 if(!valid())return
 try{
  if(view==='support')await inbox(valid)
  if(view==='settings'||view==='home')await settings(owner,valid,view)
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
 if(view==='staff'){
  el('status').textContent='Загрузка…'
  try{
   const rows=await team({action:'list'})
   if(n!==version)return
   rows.forEach(staffRow)
   el('status').textContent='Активных аккаунтов — '+rows.filter(r=>r.active).length
  }catch(e){if(n===version)el('status').textContent=e.message}
 }
}
async function enter(user){
  member=await membership()
  const role=member.role==='owner'?'Владелец':'Сотрудник'
  el('who').textContent=user.email
  el('role').textContent=role
  el('identity').textContent=el('email').textContent=role+' · '+user.email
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
el('staff').onsubmit=async e=>{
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
  if(old.role!==next.role)await render()
 }catch(err){if(old===member){if(err.network)reset(err.message);else await leave(err.message)}}
}
window.onhashchange=render
el('logout').onclick=()=>leave()
const savedUnit=localStorage.getItem('sd.admin.unit')
el('unit').value=['RUB','GRAM','XTR'].includes(savedUnit)?savedUnit:'USD'
el('unit').onchange=()=>{
 localStorage.setItem('sd.admin.unit',el('unit').value)
 if(member)render()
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
 const dlg=node('dialog'),f=node('form'),controls=node('footer')
 const id=crypto.randomUUID(),ok=node('button','Подтвердить','primary'),out=node('output')
 f.innerHTML=fields
 f.prepend(node('h2',title),node('p',subtitle))
 controls.append(makeButton('Отмена',()=>dlg.close()),ok)
 f.append(out,controls);dlg.append(f);document.body.append(dlg)
 dlg.onclose=()=>dlg.remove()
 dlg.showModal()
 f.onsubmit=async e=>{
  e.preventDefault()
  if(ok.disabled)return
  try{
   const cmd=prepare(Object.fromEntries(new FormData(f)))
   if(!cmd)return
   ok.disabled=true
   await team({...cmd,request:id})
   dlg.close()
   await render()
   el('status').textContent='Изменения сохранены'
  }catch(err){out.textContent=err.message;ok.disabled=false}
 }
 return f
}
async function settings(owner,valid,view){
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
 if(view==='home'){
  const {count,error}=await client.from('shadrop_tickets').select('id',{count:'exact',head:true}).neq('status','closed')
  if(valid()&&!error){
   const link=node('a','Открытые заявки · '+count,'more')
   link.href='#support'
   box.append(link)
  }
 }
}
const labels={open:'Открыта',progress:'В работе',waiting:'Ждём игрока',closed:'Закрыта'}
let filter='active',poll
async function inbox(valid){
 const panel=el('ops')
 panel.hidden=false
 const id=location.hash.match(/^#support\/(\d+)$/)?.[1]
 const top=node('section'),content=node('div')
 panel.append(top,content)
 let busy=false,previous='',page=0
 const thread=node('div',null,'thread')
 const input=node('textarea'),send=node('button','Отправить','primary'),state=node('select')
 if(!id){
  for(const [key,label] of Object.entries({active:'Незакрытые',...labels,all:'Все'})){
   const btn=makeButton(label,()=>{filter=key;render()})
   btn.setAttribute('aria-pressed',String(filter===key))
   top.append(btn)
  }
 }else{
  top.append(makeButton('← Все заявки',()=>location.hash='support'))
  for(const [key,label] of Object.entries(labels))state.add(new Option(label,key))
  state.setAttribute('aria-label','Статус обращения')
  state.onchange=async()=>{
   state.disabled=true
   try{await team({action:'status',ticket:id,status:state.value,request:crypto.randomUUID()});await update()}
   catch(e){el('status').textContent=e.message;previous=''}
   finally{state.disabled=false}
  }
  top.append(state)
  const form=node('form')
  input.maxLength=2000;input.required=true;input.placeholder='Ответ игроку'
  form.append(input,send)
  form.onsubmit=async e=>{
   e.preventDefault()
   if(!input.value.trim()||send.disabled)return
   send.disabled=true
   try{
    await team({action:'reply',ticket:id,body:input.value.trim(),request:crypto.randomUUID()})
    input.value=''
    await update()
   }catch(err){el('status').textContent=err.message}
   finally{send.disabled=input.disabled}
  }
  panel.append(thread,form)
 }
 async function update(){
  if(!valid()||document.hidden||busy)return
  busy=true
  try{
   let q=client.from('shadrop_tickets').select('id,subject,status,telegram_id,updated_at,shadrop_players(first_name,username)').order('updated_at',{ascending:false})
   if(id)q=q.eq('id',id)
   else if(filter==='active')q=q.neq('status','closed')
   else if(filter!=='all')q=q.eq('status',filter)
   const {data,error}=await q.range(page*30,page*30+30)
   if(!valid())return
   if(error)throw error
   if(!id){
    content.replaceChildren()
    for(const t of data.slice(0,30)){
     const a=node('a',null,'ticket')
     a.href='#support/'+t.id
     const name=t.shadrop_players?.first_name||'Игрок'
     a.append(node('small','#'+t.id+' · '+name+' · '+t.telegram_id),node('b',t.subject),node('span',labels[t.status]),node('small',new Date(t.updated_at).toLocaleString('ru')))
     content.append(a)
    }
    if(!data.length)content.append(node('p','Нет заявок с таким статусом'))
    if(page)content.append(makeButton('← Назад',()=>{page--;update()}))
    if(data.length>30)content.append(makeButton('Далее →',()=>{page++;update()}))
   }else{
    const t=data[0]
    if(!t){el('status').textContent='Заявка не найдена';input.disabled=send.disabled=state.disabled=true;return}
    if(previous!==t.updated_at){
     const {data:messages,error}=await client.from('shadrop_messages').select('id,body,created_at,agent,has_photo').eq('ticket_id',id).order('id',{ascending:false}).limit(1000)
     if(!valid())return
     if(error)throw error
     content.replaceChildren(node('h2','#'+id+' · '+t.subject))
     const link=node('a',(t.shadrop_players?.first_name||'Игрок')+' · '+t.telegram_id,'more')
     link.href='#users/'+t.telegram_id
     content.append(link)
     state.value=t.status
     input.disabled=send.disabled=t.status==='closed'
     thread.replaceChildren()
     for(const m of messages.reverse()){
      const msg=node('div',null,m.agent?'mine':'theirs')
      msg.append(node('small',(m.agent?'Поддержка':'Игрок')+' · '+new Date(m.created_at).toLocaleString('ru')),node('div',m.body))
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
         show.replaceWith(img)
         if(stick)thread.scrollTop=thread.scrollHeight
        }catch{show.disabled=false;show.textContent='Загрузить ещё раз'}
       }
       msg.append(show)
       show.onclick()
      }
      thread.append(msg)
     }
     thread.scrollTop=thread.scrollHeight
     previous=t.updated_at
    }
   }
   el('status').textContent='Обновлено в '+new Date().toLocaleTimeString('ru')
  }catch{if(valid())el('status').textContent='Не удалось загрузить переписку'}finally{busy=false}
 }
 clearInterval(poll)
 poll=setInterval(()=>{if(valid())update();else clearInterval(poll)},8000)
 await update()
}
resume()
