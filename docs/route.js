import {loadPlayers} from './players.js?v=1'
import {createClient} from './supabase.js?v=2.120.1'
import {key,url} from './project.js?v=49968e0-1'
const client=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:true,detectSessionInUrl:false}})
const el=id=>document.getElementById(id)

const pages={
 home:['Обзор','M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z'],
 users:['Пользователи','M15 21v-2a6 6 0 0 0-12 0v2 M9 3a4 4 0 1 0 .1 0 M16 4q6 3 0 7 M17 14q5 1 5 7'],
 payments:['Транзакции','M3 7h18l-5-5 M21 17H3l5 5'],
 gifts:['Подарки','M3 8h18v5H3z M5 13v8h14v-8 M12 8v13 M12 8Q1 8 6 3Q10 1 12 8Q23 8 18 3Q14 1 12 8'],
 banners:['Баннеры','M3 4h18v16H3z M3 17l5-5 4 4 4-6 5 7 M8 8h1'],
 staff:['Сотрудники','M12 2 3 6v6q0 6 9 10 9-4 9-10V6z M8 12l3 3 5-6'],
 settings:['Настройки','M3 7h5m5 0h8M3 17h9m5 0h4 M8 7a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0 M12 17a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0']
}
function icon(k){return '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="'+pages[k][1]+'"/></svg>'}
let member=null, version=0
function reset(message=''){
 version++
 member=null
 el('dashboard').hidden=true
 el('login').hidden=false
 for(const id of ['players','stafflist','links','who','identity','email','last','gallery','role'])el(id).replaceChildren()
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
 if(error)throw Error('Не удалось проверить доступ. Войдите ещё раз.')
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
 if(item.role==='owner')return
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
 await loadPlayers(client,view,()=>n===version)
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
el('login').onsubmit=async e=>{
 e.preventDefault()
 const form=e.target,btn=form.querySelector('button'),out=form.querySelector('output')
 btn.disabled=true
 out.textContent='Проверяем доступ…'
 try{
  const {data,error}=await client.auth.signInWithPassword({email:form.elements.email.value.trim(),password:form.elements.password.value})
  form.elements.password.value=''
  if(error){out.textContent=error.status===429?'Слишком много попыток. Попробуйте позже.':error.status===400?'Неверная почта или пароль.':'Не удалось войти. Проверьте соединение и подтверждение почты.';return}
  member=await membership()
  const role=member.role==='owner'?'Владелец':'Сотрудник'
  el('who').textContent=data.user.email
  el('role').textContent=role
  el('identity').textContent=el('email').textContent=role+' · '+data.user.email
  el('last').textContent='Вход выполнен '+new Date(data.user.last_sign_in_at).toLocaleString('ru')
  el('login').hidden=true
  el('dashboard').hidden=false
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
async function check(refresh=false){
 const old=member
 if(!old)return
 try{
  const next=await membership()
  if(old!==member)return
  member=next
  if(refresh||old.role!==next.role)await render()
 }catch(err){if(old===member)await leave(err.message)}
}
window.onhashchange=render
el('logout').onclick=()=>leave()
el('refresh').onclick=()=>check(true)
setInterval(()=>{
 if(!document.hidden)check(location.hash===''||location.hash==='#home')
},30000)
document.addEventListener('visibilitychange',()=>{if(!document.hidden)check()})
window.addEventListener('pageshow',e=>{if(e.persisted)location.reload()})
reset()
el('login').querySelector('button').disabled=false
