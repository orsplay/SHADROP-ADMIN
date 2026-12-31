import {permissionNote} from './permissions.js?v=1'
import {periodPicker,icon} from './overview.js?v=ui6'
import {pagination} from './pagination.js?v=1'

const kinds={daily_reset:'Сброс «Подарка дня»',permissions:'Права сотрудника',reply:'Ответ в поддержке',status:'Статус обращения',block:'Доступ игрока',
 credit:'Начисление',debit:'Списание',gift:'Выдача подарка',maintenance:'Техработы'}

export async function journal(client,root,valid,members,labels){
 root.hidden=false
 root.innerHTML=`<div class="report journal">
  <div class="journal-filters">
   <input type="search" aria-label="Игрок" placeholder="Имя, @ник или ID игрока" maxlength="80">
   <select aria-label="Сотрудник"><option value="">Все сотрудники</option></select>
   <select aria-label="Действие"><option value="">Все действия</option></select>
   <button class="journal-refresh" title="Обновить журнал" aria-label="Обновить журнал">${icon('reset')}</button>
  </div>
  <div class="period-info" role="status"></div>
  <div class="work-card journal-results">
   <table hidden><thead><tr><th>Дата и время</th><th>Сотрудник</th><th>Действие</th><th>Игрок</th><th>Подробности</th></tr></thead><tbody></tbody></table>
  </div>
 </div>`
 const box=root.firstElementChild
 const find=s=>box.querySelector(s)
 const [employee,kind]=box.querySelectorAll('select')
 const search=find('input'),status=find('.period-info'),rows=find('tbody'),table=find('table')
 const names=new Map(members.map(m=>[m.user_id,m.email]))
 for(const m of members)employee.add(new Option(m.email+(m.active?'':' · приостановлен'),m.user_id))
 for(const [id,title] of Object.entries(kinds))kind.add(new Option(title,id))
 const stamp=new Intl.DateTimeFormat('ru-RU',{dateStyle:'short',timeStyle:'medium',timeZone:'UTC'})
 function add(entry){
  const tr=rows.insertRow()
  tr.insertCell().textContent=stamp.format(new Date(entry.at))
  tr.insertCell().textContent=names.get(entry.actor)||'Бывший сотрудник'
  const action=tr.insertCell()
  action.textContent=kinds[entry.kind]||entry.kind
  action.dataset.kind=entry.kind
  const player=tr.insertCell(),details=tr.insertCell()
  if(entry.player){
   const link=document.createElement('a')
   link.href='#users/'+entry.player
   link.textContent=entry.username?'@'+entry.username:entry.name||entry.player
   link.title='ID '+entry.player
   player.append(link)
  }else player.textContent='—'
  const ticket=['reply','status'].includes(entry.kind)&&/^#(\d+)\s*(\w*)$/.exec(entry.detail)
  if(entry.kind==='permissions')details.textContent=permissionNote(entry.detail,names)
  else if(ticket){
   const link=document.createElement('a')
   link.href='#support/'+ticket[1]
   link.textContent='№ '+ticket[1]
   details.append(link)
   if(ticket[2])details.append(' · '+(labels[ticket[2]]||ticket[2]))
  }else details.textContent=entry.detail||'—'
 }
 const pages=pagination(find('.journal-results'),load)
 let period,seq=0,timer
 function reset(){
  clearTimeout(timer)
  seq++
  period=null
  rows.replaceChildren()
  table.hidden=true
  pages.hide()
 }
 async function load(index=0){
  if(!valid()||!period)return
  const id=++seq
  status.textContent='Загрузка…'
  try{
   const {data,error}=await client.rpc('shadrop_owner_journal',{...period,employee:employee.value||null,
    action_kind:kind.value||null,player_search:search.value.trim(),skip_rows:index*pages.size,page_size:pages.size})
   if(id!==seq||!valid())return
   if(error||!data)throw Error()
   rows.replaceChildren()
   for(const entry of data.items)add(entry)
   status.textContent=data.total?'Действий · '+data.total.toLocaleString('ru-RU'):'По этим условиям действий нет'
   table.hidden=!data.items.length
   pages.show(index,data.total)
  }catch{
   if(id!==seq||!valid())return
   table.hidden=true
   pages.hide()
   status.textContent='Не удалось загрузить журнал. Нажми «Обновить».'
  }
 }
 search.oninput=()=>{
  seq++
  clearTimeout(timer)
  timer=setTimeout(()=>load(),250)
 }
 employee.onchange=kind.onchange=find('.journal-refresh').onclick=()=>{clearTimeout(timer);load()}
 await periodPicker(box,valid,reset,(start,end)=>{
  period={start_day:start,end_day:end}
  return load()
 })
}
