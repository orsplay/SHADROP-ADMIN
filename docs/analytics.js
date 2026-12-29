import {graph,icon,periodPicker} from './overview.js?v=ui5'
import {amountHTML} from './money.js?v=2'

const count=n=>n.toLocaleString('ru-RU')
const date=d=>d.split('-').reverse().join('.')
const money=n=>n==null?'—':amountHTML(n/3)

function showModes(box,modes){
 const labels={upgrade:'Апгрейд',cases:'Кейсы'}
 const profit=m=>m.prizes==null?null:m.stakes-m.prizes
 const total=modes.every(m=>profit(m)!=null)?modes.reduce((s,m)=>s+profit(m),0):null
 const rows=modes.slice().sort((a,b)=>(profit(b)??-Infinity)-(profit(a)??-Infinity))
 const result=n=>`<b class="mode-profit ${n>0?'gain':n<0?'loss':''}">${money(n)}</b>`
 box.innerHTML=`
  <div class="work-heading"><h2>${icon('game')}Прибыль по режимам</h2>${modes.length?result(total):''}</div>
  ${rows.length?`<div class="mode-list">
   <div class="mode-head"><span>Режим</span><span>Игроки</span><span>Игры</span><span>Ставки</span><span>Выигрыши</span><span>Маржа</span><span>Прибыль</span></div>
   ${rows.map(m=>{
    const net=profit(m)
    const margin=m.stakes&&net!=null?(100*net/m.stakes).toLocaleString('ru-RU',{maximumFractionDigits:1})+'%':'—'
    return `<div class="mode-row">
     <b>${labels[m.mode]||'Другой режим'}</b>
     <span data-label="Игроки">${count(m.players)}</span><span data-label="Игры">${count(m.games)}</span>
     <span data-label="Ставки">${money(m.stakes)}</span><span data-label="Выигрыши">${money(m.prizes)}</span>
     <span data-label="Маржа">${margin}</span>${result(net)}
    </div>`
   }).join('')}
  </div>`:'<div class="mode-empty">За этот период игр не было</div>'}
  <div class="analytics-note">Ставки минус выигрыши, без общих бонусов и комиссий.
   ${modes.some(m=>m.prizes==null)?'Для части призов нет цены. Итог скрыт.':modes.some(m=>m.estimated)?'Часть призов из кейсов оценена по текущему каталогу.':''}
  </div>`
 box.hidden=false
}

export async function analytics(client,root,valid){
 root.hidden=false
 root.innerHTML=`<div class="report analytics">
  <div class="work-card stats">
   <div class="kpis"></div>
   <div class="activity">
    <div class="work-heading"><h2>${icon('users')}Аудитория</h2>
     <div class="online" title="Обращались к приложению за последние 2 минуты">Онлайн <b>—</b></div>
    </div>
    <div class="period-info" role="status"></div>
    <div class="keys"><span>Активные</span><span>Новые</span></div>
    <div class="diagram"></div>
   </div>
  </div>
  <div class="analytics-note coverage"></div>
  <div class="work-card modes" hidden></div>
 </div>`
 const report=root.firstElementChild
 const find=s=>report.querySelector(s)
 const online=find('.online'),status=find('.period-info'),chart=find('.diagram')
 const kpis=find('.kpis'),box=find('.modes'),note=find('.coverage')
 let polling=false
 async function request(args){
  try{
   const {data,error}=await client.rpc('shadrop_owner_analytics',args)
   return error?null:data
  }catch{return null}
 }
 function setOnline(value){
  online.querySelector('b').textContent=value==null?'—':count(value)
  online.classList.toggle('live',value!=null)
 }
 await periodPicker(report,valid,()=>{
  kpis.replaceChildren()
  chart.replaceChildren()
  box.hidden=true
  note.textContent=''
 },async(start,end,current)=>{
  const data=await request({start_day:start,end_day:end})
  if(!current())return
  setOnline(data?.online)
  if(!data?.points?.length){
   status.textContent='Не удалось загрузить аналитику. Выбери период ещё раз.'
   return
  }
  status.textContent=data.start===data.end?date(data.start):date(data.start)+' — '+date(data.end)
  const metrics=[
   ['users','Активные игроки',data.visitors],
   ['deposits','Регистрации',data.registered],
   ['reset','Вернулись',data.returned],
   ['game','Сыграли',data.players]
  ]
  kpis.innerHTML=metrics.map(([key,title,n])=>`<div class="kpi"><h2>${icon(key)}${title}</h2><strong>${count(n)}</strong></div>`).join('')
  note.textContent='Вернулись — заходили в выбранный период после дня регистрации.'
  if(!data.trackedFrom||data.start<=data.trackedFrom)
   note.textContent+=data.trackedFrom?' До '+date(data.trackedFrom)+' учтены только регистрации, входы и игры.':' Пока учтены только регистрации, входы и игры.'
  graph(chart,data.points.map(p=>({d:p.d,incoming:p.visitors,outgoing:p.registered})),data.unit,1,'people')
  showModes(box,data.modes)
 })
 return async()=>{
  if(!valid()||document.hidden||polling)return
  polling=true
  const data=await request({online_only:true})
  polling=false
  if(valid())setOnline(data?.online)
 }
}
