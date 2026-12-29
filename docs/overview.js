import {risks,markRisk} from './risk.js?v=1'
import {pagination} from './pagination.js?v=1'
import {details} from './payments.js?v=ui6'
import {balanceLabel,amountHTML,convert} from './money.js?v=2'

const paths={
 home:'M3 11q0-2 2-3.5L9 4.3q3-2.5 6 0l4 3.2q2 1.5 2 3.5v5q0 5-5 5H8q-5 0-5-5z M10 17h4',
 users:'M11 7a3.6 3.6 0 1 1-7.2 0 3.6 3.6 0 1 1 7.2 0 M2 18q0-5 6-5t6 5q0 2-2 2H4q-2 0-2-2 M15 4a3.4 3.4 0 0 1 0 6.7 M17 13q5 .7 5 5 0 2-3 2h-1',
 payments:'M3 9c0-2 1-3 3-3h14m-3-3 3 3-3 3 M21 15c0 2-1 3-3 3H4m3-3-3 3 3 3',
 gifts:'M5 8h14a2 2 0 0 1 0 5H5a2 2 0 0 1 0-5 M5 13v4q0 4 4 4h6q4 0 4-4v-4 M12 8v13 M12 8C1 8 6-3 12 8C18-3 23 8 12 8',
 support:'M12 3C6 3 2 6 2 11q0 4 3 6l-.5 3q0 1.5 1.5 1l4.8-2C18 20 22 16 22 11S18 3 12 3Z M8 11h.2 M12 11h.2 M16 11h.2',
 staff:'M10 3q2-1 4 0l4 1.5q2 .7 2 3V11q0 6-6 10-2 1.2-4 0-6-4-6-10V7.5q0-2.3 2-3Z M8.7 12l2.2 2.2 4.5-4.6',
 game:'M8 6h8c3 0 4 3 5.3 9q1.4 7-4.3 2l-1.6-1.5H8.6L7 17q-5.7 5-4.3-2C4 9 5 6 8 6 M6.5 11h4m-2-2v4 M15 12h.2 M17.5 10h.2',
 calendar:'M7 3v4m10-4v4M3 10h18M8 5h8q5 0 5 5v6q0 5-5 5H8q-5 0-5-5v-6q0-5 5-5 M8 15h.2m3.7 0h.2',
 clock:'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0 M12 7v5l3 2',
 reset:'M4 5v5h5 M4 10a8 8 0 1 1 1 7',
 export:'M12 15V3m-4 4 4-4 4 4 M4 13v4q0 4 4 4h8q4 0 4-4v-4',
 withdrawals:'M12 16V3m-5 5 5-5 5 5 M4 14v5a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-5',
 deposits:'M12 3v13m-5-5 5 5 5-5 M4 14v5a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-5',
 balance:'M20 8H5a2 2 0 0 1 0-4h13v4 M3 6v12a2 2 0 0 0 2 2h15V8 M21 12h-5a2 2 0 0 0 0 4h5z',
 chart:'M3 4v16h18 M7 14l4-5 4 3 6-8',
 right:'m9 6 6 6-6 6',empty:'M3 13l4-9h10l4 9v7H3z M3 13h5l2 3h4l2-3h5'
}
export function icon(name){
 return '<svg class="work-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.35" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="'+paths[name]+'"/></svg>'
}
const number=n=>n.toLocaleString('ru-RU')
const isoDate=ms=>new Date(ms).toISOString().slice(0,10)
const dayLabel=d=>d.slice(0,10).split('-').reverse().join('.')
const presets=[[1,'Сегодня'],[7,'7 дней'],[30,'30 дней'],[90,'90 дней'],[0,'Всё время']]
let period={days:30}
let profitExpanded=false
async function showProfit(box,client,start,end,valid){
 box.textContent='Считаем прибыль…'
 try{
  const {data:r,error}=await client.rpc('shadrop_owner_profit',{start_day:start,end_day:end})
  if(!valid())return
  if(error||!r)throw Error()
  const money=n=>n==null?'—':amountHTML(n/3)
  const metric=(key,name,n)=>`<span><span>${icon(key)}${name}</span><strong>${money(n)}</strong></span>`
  const row=(name,n)=>`<div><dt>${name}</dt><dd>${money(n)}</dd></div>`
  const a=r.rewards
  const details=document.createElement('details')
  details.open=profitExpanded
  details.ontoggle=()=>{profitExpanded=details.open}
  details.innerHTML=`
   <summary>
    ${metric('chart','Прибыль проекта',r.profit)}
    ${metric('withdrawals','Выплачено',r.paid)}
    ${metric('gifts','Выдано бонусов',r.bonuses)}
    ${metric('payments','Комиссии',r.fees)}
    ${icon('right')}
   </summary>
   <div class="profit-lines">
    <section><h2>Расчёт прибыли</h2><dl>
     ${row('Ставки',r.stakes)}
     ${row('Выигрыши',r.prizes==null?null:-r.prizes)}
     ${row('Бонусы',r.bonuses==null?null:-r.bonuses)}
     ${row('За вывод подарков',r.fees+r.refunds)}
     ${r.refunds?row('Возврат комиссий',-r.refunds):''}
    </dl></section>
    <section><h2>Бонусы</h2><dl>
     ${row('Ежедневные и за уровни',(a.level_reward??0)+(a.level_up??0))}
     ${row('Задания и промокоды',(a.task_reward??0)+(a.promo??0))}
     ${row('Рейкбэк и кешбэк',(a.rakeback??0)+(a.cashback??0))}
     ${row('За друзей',a.friends??0)}
     ${row('Доход от стейкинга',(a.stake_income??0)+(a.stake_return??0))}
    </dl></section>
    <section><h2>Выплаты</h2><dl>
     ${row('Деньги',r.money)}
     ${row('Подарки · '+number(r.giftCount)+' шт.',r.gifts)}
    </dl><p>Считаем по дате выдачи. Стоимость выигрышей уже вычли из ставок.</p></section>
   </div>
   <p>Расчёт по внутренним ценам. Сетевые комиссии и расходы проекта не учтены.${r.estimates&&r.prizes!=null?' Ранние призы из кейсов оценены по каталогу.':''}</p>`
  if(r.profit>0)details.className='positive'
  if(r.profit<0)details.className='negative'
  box.replaceChildren(details)
  if(r.profit==null)box.append('Не хватает данных для расчёта прибыли за этот период.')
 }catch{
  if(valid())box.textContent='Не удалось рассчитать прибыль. Выбери период ещё раз.'
 }
}

export async function report(root,client,valid,player=null,overview=null,owner=false){
 root.classList.add('report')
 root.innerHTML=`
 ${owner?'<div class="profit" aria-label="Прибыль за период" hidden></div>':''}
 <div class="work-card stats">
  <div class="kpis"></div>
  <div class="activity">
   <div class="work-heading"><h2>${icon('clock')}Движение средств</h2>
    <button class="csv" disabled title="Скачать CSV">${icon('export')}CSV</button>
   </div>
   <div class="period-info" role="status"></div>
   <div class="keys"><span>Пополнения</span><span>Выводы</span></div>
   <div class="diagram"></div>
  </div>
 </div>`
 const find=s=>root.querySelector(s)
 const status=find('.period-info'),csv=find('.csv')
 const kpis=find('.kpis'),chart=find('.diagram'),profit=find('.profit')
 function metric(key,title,value,href){
  const cell=document.createElement(href?'a':'div')
  if(href)cell.href=href
  cell.className='kpi'
  cell.innerHTML='<h2>'+icon(key)+title+'</h2><strong>'+value+'</strong>'
  kpis.append(cell)
 }
 await periodPicker(root,valid,()=>{
  csv.disabled=true
  chart.replaceChildren();kpis.replaceChildren()
  if(profit)profit.hidden=true
 },async(start,end,current)=>{
  if(profit){
   profit.hidden=false
   showProfit(profit,client,start,end,current)
  }
  const {data,error}=await client.rpc('shadrop_admin_flows',{start_day:start,end_day:end,player_id:player})
  if(!current())return
  if(error||!data?.points?.length){status.textContent='Не удалось загрузить период. Выбери его ещё раз.';return}
  const points=data.points
  const sum=key=>points.reduce((s,d)=>s+Number(d[key]),0)
  const count=sum('operations')
  const label=data.start===data.end?dayLabel(data.end):dayLabel(data.start)+' — '+dayLabel(data.end)
  status.textContent=label+' · Операций '+number(count)
  if(overview)metric('users','Всего игроков',number(overview.users),'#users')
  metric('deposits','Пополнения',amountHTML(sum('incoming')/3),overview?'#payments':null)
  metric('withdrawals',owner?'Выводы по дате заявки':'Выводы',amountHTML(sum('outgoing')/3),overview?'#payments':null)
  if(overview)metric('balance','Баланс игроков',amountHTML(overview.balance/3),'#users')
  else metric('payments','Разница',amountHTML((sum('incoming')-sum('outgoing'))/3))
  const currency=document.getElementById('unit').value
  const unitRate=convert(1/3)
  if(!unitRate){status.textContent='Курс недоступен. Выбери другую валюту.';return}
  graph(chart,points,data.unit,unitRate,currency)
  csv.disabled=false
  csv.onclick=()=>{
   const value=x=>Number((x*unitRate).toFixed(6)).toString().replace('.',',')
   const rows=points.map(d=>[d.d,value(d.incoming),value(d.outgoing),d.operations].join(';'))
   const file=new Blob(['\ufeffДата;Пополнения '+currency+';Выводы '+currency+';Операции\r\n'+rows.join('\r\n')],{type:'text/csv;charset=utf-8'})
   const a=document.createElement('a')
   a.href=URL.createObjectURL(file)
   a.download='SHADROP-'+data.start+'-'+data.end+'.csv'
   a.click()
   setTimeout(()=>URL.revokeObjectURL(a.href),1000)
  }
 })
}

export async function periodPicker(root,valid,reset,show){
 root.insertAdjacentHTML('afterbegin',`
 <div class="period">
  <div class="presets"><b>${icon('calendar')}Период</b>${presets.map(([n,s])=>`<button data-days="${n}">${s}</button>`).join('')}</div>
  <div class="calendar"><input type="date" aria-label="С даты">—<input type="date" aria-label="По дату">
   <button class="clear-period" aria-label="Сбросить период" title="Сбросить период">${icon('reset')}</button>
  </div>
 </div>
`)
 const [from,to]=root.querySelectorAll('.period input')
 const buttons=root.querySelectorAll('[data-days]'),status=root.querySelector('.period-info')
 let seq=0
 async function load(p){
  const id=++seq,today=isoDate(Date.now())
  const start=p.days==null?p.start:p.days?isoDate(Date.now()-(p.days-1)*86400000):null
  const end=p.days==null?p.end:today
  from.max=to.max=today
  from.value=start||'';to.value=end||''
  for(const button of buttons)button.setAttribute('aria-pressed',String(+button.dataset.days===p.days))
  reset()
  if(!end||end>today||start>end||start&&start<'2000-01-01'){
   status.textContent='Проверь даты начала и конца периода'
   return
  }
  period=p
  status.textContent='Загрузка…'
  await show(start,end,()=>valid()&&id===seq)
 }
 for(const button of buttons)button.onclick=()=>load({days:+button.dataset.days})
 root.querySelector('.clear-period').onclick=()=>load({days:30})
 from.onchange=to.onchange=()=>load({start:from.value||null,end:to.value})
 await load(period)
}

export function graph(chart,points,unit,rate,currency){
 const people=currency==='people'
 const [first,second]=people?['Активные','Новые']:['Пополнения','Выводы']
 const format=people?number:balanceLabel
 const n=points.length
 const max=Math.max(0,...points.flatMap(d=>[d.incoming,d.outgoing]))*rate
 const power=10**Math.floor(Math.log10((max||5)/5))
 const rawStep=power*([1,1.5,2,2.5,3,4,5,6,8,10].find(v=>v*power*5>=max)||10)
 const step=people?Math.ceil(rawStep):rawStep
 const compact=new Intl.NumberFormat('ru',{notation:'compact',maximumSignificantDigits:3})
 const suffix={people:'чел.',USD:'$',RUB:'₽',XTR:'★',GRAM:'GRAM'}[currency]
 const x=i=>1000*i/(n-1)
 const height=value=>100-100*value*rate/(step*5)
 const caption=d=>unit==='hour'?d.slice(11):unit==='month'?d.slice(5,7)+'.'+d.slice(2,4):dayLabel(d).slice(0,5)
 function line(key,color){
  let y=height(points[0][key]),path='M0 '+y
  for(let i=1;i<n;i++){
   const prev=y,mid=(x(i-1)+x(i))/2
   y=height(points[i][key])
   path+=' C'+mid+' '+prev+' '+mid+' '+y+' '+x(i)+' '+y
  }
  return `<defs><linearGradient id="${key}" x2="0" y2="1"><stop stop-color="${color}" stop-opacity=".19"/><stop offset="1" stop-color="${color}" stop-opacity=".015"/></linearGradient></defs>
   <path d="${path} V100 H0 Z" fill="url(#${key})"/><path d="${path}" stroke="${color}" stroke-width="1.8" vector-effect="non-scaling-stroke" fill="none"/>`
 }
 chart.innerHTML=`<div class="scale"></div><div class="grid-plot"><svg viewBox="0 0 1000 100" preserveAspectRatio="none" aria-hidden="true">${line('outgoing','#a492ff')}${line('incoming','#ffcd00')}</svg><div class="chart-tip" hidden><time></time><span></span><span></span></div></div>`
 const grid=chart.lastElementChild,tip=grid.querySelector('.chart-tip')
 for(let i=5;i>=0;i--){
  const label=document.createElement('span')
  label.textContent=compact.format(i*step)+(i===5?' '+suffix:'')
  chart.firstElementChild.append(label)
 }
 const ticks=Math.min(n,14)
 const show=Array.from({length:ticks},(_,i)=>Math.round(i*(n-1)/(ticks-1)))
 const small=new Set(Array.from({length:6},(_,i)=>show[Math.round(i*(ticks-1)/5)]))
 for(const [i,d] of points.entries()){
  const b=document.createElement('button')
  b.className='day'
  const when=unit==='day'?dayLabel(d.d):unit==='hour'?dayLabel(d.d)+' · '+caption(d.d):d.d.slice(5,7)+'.'+d.d.slice(0,4)
  const incoming=format(d.incoming),outgoing=format(d.outgoing)
  b.setAttribute('aria-label',when+' · '+first+' '+incoming+' · '+second+' '+outgoing)
  b.style.left=x(i)/10+'%'
  b.style.width=100/(n-1)+'%'
  b.style.setProperty('--in',height(d.incoming)+'%')
  b.style.setProperty('--out',height(d.outgoing)+'%')
  b.tabIndex=i===0?0:-1
  b.onkeydown=e=>{
   if(!['ArrowLeft','ArrowRight'].includes(e.key))return
   e.preventDefault()
   const next=e.key==='ArrowRight'?b.nextElementSibling:b.previousElementSibling
   if(next?.classList.contains('day'))next.focus()
  }
  if(show.includes(i)){
   const label=document.createElement('span')
   if(small.has(i))label.className='small-tick'
   label.textContent=caption(d.d)
   b.append(label)
  }
  function inspect(){
   grid.querySelector('.marked')?.classList.remove('marked')
   b.classList.add('marked')
   tip.firstChild.textContent=when
   tip.children[1].textContent=incoming+' · '+first
   tip.children[2].textContent=outgoing+' · '+second
   tip.hidden=false
   const x0=grid.clientWidth*i/(n-1),w=tip.offsetWidth
   tip.style.left=Math.max(0,Math.min(grid.clientWidth-w,x0+w+12>grid.clientWidth?x0-w-12:x0+12))+'px'
   tip.style.top=Math.min(height(d.incoming),height(d.outgoing))<45?'54%':'6%'
  }
  b.onfocus=()=>{
   grid.querySelector('button[tabindex="0"]').tabIndex=-1
   b.tabIndex=0
   inspect()
  }
  b.onmouseenter=b.onclick=inspect
  b.onblur=b.onmouseleave=()=>{b.classList.remove('marked');tip.hidden=true}
  grid.append(b)
 }
}
const labels={pending:'Ожидает',processing:'В работе',paid:'Выплачено',rejected:'Отклонена',cancelled:'Отменена'}
async function queue(client,box,valid,all,team){
 box.innerHTML='<div class="work-heading"><h2>'+icon('withdrawals')+(all?'Заявки':'Последние заявки на вывод')+'</h2>'+(all?'<select aria-label="Статус"><option value="">Все статусы</option>'+Object.entries(labels).map(([v,l])=>'<option value="'+v+'">'+l+'</option>').join('')+'</select>':'<a href="#withdrawals">Все '+icon('right')+'</a>')+'</div><div class="scroll"><table><thead><tr><th>Пользователь</th><th>Сумма</th><th>Способ</th><th>Дата</th><th>Статус</th></tr></thead><tbody></tbody></table></div><div class="zero"></div>'
 const filter=box.querySelector('select'),body=box.querySelector('tbody'),empty=box.querySelector('.zero')
 const pager=all?pagination(box,load):null
 let seq=0
 async function load(page){
  const n=++seq,size=all?pager.size:5
  let query=client.from('shadrop_withdrawals').select('id,telegram_id,amount_thirds,method,created_at,status,shadrop_players(first_name,username,photo_url)',all?{count:'exact'}:{}).order('created_at',{ascending:false}).order('id',{ascending:false})
  if(filter?.value)query=query.eq('status',filter.value)
  const {data,error,count}=await query.range(page*size,(page+1)*size-1)
  if(!valid()||seq!==n)return
  if(!error&&page&&!data.length)return load(0)
  body.replaceChildren()
  pager?.show(page,error?0:count)
  box.querySelector('.scroll').hidden=!data?.length
  empty.hidden=!!data?.length
  empty.innerHTML=icon('empty')+(error?'Не удалось загрузить заявки':'Заявок пока нет')
  if(error)return
  const rows=data.slice(0,size)
  const pending=rows.filter(item=>item.method==='GRAM'&&item.status==='pending')
  const reports=team?await risks(client,pending.map(item=>item.telegram_id)):{}
  if(!valid()||seq!==n)return
  for(const item of rows){
   const tr=body.insertRow(),link=document.createElement('a')
   tr.tabIndex=0
   tr.onclick=e=>{if(!e.target.closest('a'))details({...item,...item.shadrop_players,ref:'W'+item.id,kind:'withdrawal',amount:-item.amount_thirds,category:'out'},item.method==='GRAM'?team:null,client,()=>{if(valid())load(page)})}
   tr.onkeydown=e=>{if(e.key==='Enter'&&e.target===tr)tr.click()}
   link.href='#users/'+item.telegram_id
   link.textContent=item.shadrop_players?.first_name||item.telegram_id
   tr.insertCell().append(link)
   for(const v of [balanceLabel(item.amount_thirds),item.method,new Date(item.created_at).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:'short'})])tr.insertCell().textContent=v
   const tag=document.createElement('span')
   tag.textContent=labels[item.status];tag.className='badge '+item.status
   if(team&&pending.includes(item)){
    const r=reports[item.telegram_id]
    if(!r||r.level==='high')markRisk(tag,r,true)
   }
   tr.insertCell().append(tag)
  }
 }
 if(filter)filter.onchange=()=>load(0)
 await load(0)
}
export async function overview(client,valid,all,team=null){
 const root=document.getElementById('ops')
 root.hidden=false
 const box=document.createElement('div')
 box.className='work-card requests'
 if(all){root.append(box);return queue(client,box,valid,true,team)}
 const {data,error}=await client.rpc('shadrop_overview')
 if(!valid())return
 if(error||!data)throw Error()
 const tasks=[['withdrawals','Выводы',data.requests],['support','Поддержка',data.tickets]]
 root.innerHTML=`
  <div class="work-row">
   <div class="work-card active">
    <h2>Открытые заявки</h2>
    ${tasks.map(([key,title,count])=>`<a href="#${key}">${icon(key)}${title}<b class="${count?'pending':''}">${number(count??0)}</b>${icon('right')}</a>`).join('')}
   </div>
  </div>
  <div class="home-report"></div>`
 root.append(box)
 report(root.querySelector('.home-report'),client,valid,null,data,!!team)
 await queue(client,box,valid,false,team)
}
