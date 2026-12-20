import {details} from './payments.js?v=ledger1'
import {balanceLabel} from './players.js?v=ledger1'

const paths={
 users:'M15 21v-2a5 5 0 0 0-5-5H7a5 5 0 0 0-5 5v2 M12.5 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0 M16 3.5a4 4 0 0 1 0 7.5 M17 14a6 6 0 0 1 5 6',
 payments:'M4 8h16l-5-5 M20 16H4l5 5',
 gifts:'M5 9h14q2 0 2 2t-2 2H5q-2 0-2-2t2-2z M5 13v5q0 3 3 3h8q3 0 3-3v-5 M12 9v12 M12 9C2 9 5 0 9 4l3 5 3-5c4-4 7 5-3 5',
 support:'M12 3C6 3 2 6 2 11q0 4 4 7l-1 4 6-3c7 0 11-3 11-8S18 3 12 3Z M8 11h.1 M12 11h.1 M16 11h.1',
 staff:'m12 2 8 3v6q0 7-8 11-8-4-8-11V5z M8 11l3 3 5-5',
 settings:'M20 21a8 7 0 0 0-16 0 M16 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0',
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
function spark(values){
 const lo=Math.min(...values),range=Math.max(...values)-lo
 const y=values.map(v=>range?33-28*(v-lo)/range:24)
 const step=80/(values.length-1)
 let path='M0 '+y[0]
 y.slice(1).forEach((v,i)=>{const x=(i+.5)*step;path+=' C'+x+' '+y[i]+' '+x+' '+v+' '+(i+1)*step+' '+v})
 return '<svg class="spark" viewBox="0 0 80 38" aria-hidden="true"><path d="'+path+'" stroke="currentColor" stroke-width="2" fill="none"/></svg>'
}
function metrics(data){
 const days=data.days.slice(-7)
 return [['users','Пользователи'],['deposits','Пополнения'],['withdrawals','Выводы'],['balance','Баланс']].map(([key,title])=>{
  const amounts=days.map(d=>key==='balance'?d.incoming-d.outgoing:d[key])
  const today=amounts.at(-1),delta=key==='users'?today:today-amounts.at(-2)
  const base=key==='balance'?data.balance-today:amounts.at(-2)
  const diff=key==='balance'?today:delta
  const label=key==='users'?'+'+number(today)+' сегодня':base>0?(diff>0?'+':'')+(100*diff/base).toLocaleString('ru',{maximumFractionDigits:1})+'%':diff?balanceLabel(diff)+' сегодня':'Без изменений'
  const description=key==='users'?'Новые регистрации за сегодня, UTC':key==='balance'?'Изменение с начала дня, UTC':'Сегодня по сравнению со вчерашним днём, UTC'
  const value=key==='users'?number(data.users):balanceLabel(data[key])
  let sum=data[key]
  const line=amounts.slice().reverse().map(v=>{const current=sum;sum-=v;return current}).reverse()
  return '<a class="kpi" title="'+description+'" href="#'+(key==='users'||key==='balance'?'users':'payments')+'"><h2>'+title+icon(key)+'</h2><strong>'+value.replace('★','<img src="./star.png" alt="★">')+'</strong><div><small class="'+(diff>0?'up':diff<0?'down':'')+'">'+label+'</small>'+spark(line)+'</div></a>'
 }).join('')
}
function graph(box,days){
 const group=box.querySelector('.plot'),caption=box.querySelector('.legend')
 const max=Math.max(1,...days.flatMap(d=>[d.incoming,d.outgoing]))
 group.replaceChildren()
 function info(d){
  caption.textContent=d?d.d.split('-').reverse().join('.')+' · +'+balanceLabel(d.incoming)+' / −'+balanceLabel(d.outgoing):'Зачисления и списания · UTC'
 }
 info()
 const width=700,step=width/days.length
 function line(key,color){
  const ys=days.map(d=>98-d[key]/max*92)
  let path='M'+step/2+' '+ys[0]
  ys.forEach((y,i)=>{
   const x=step*(i+.5)
   if(i)path+=' C'+(x-step/2)+' '+ys[i-1]+' '+(x-step/2)+' '+y+' '+x+' '+y
  })
  return '<defs><linearGradient id="'+key+'" x2="0" y2="1"><stop stop-color="'+color+'" stop-opacity=".22"/><stop offset="1" stop-color="'+color+'" stop-opacity="0"/></linearGradient></defs><path d="'+path+' V102 H'+step/2+' Z" fill="url(#'+key+')"/><path d="'+path+'" stroke="'+color+'" stroke-width="2.4" vector-effect="non-scaling-stroke" fill="none"/>'
 }
 group.innerHTML='<svg class="lines" viewBox="0 0 700 104" preserveAspectRatio="none" aria-hidden="true">'+line('outgoing','#8995ff')+line('incoming','#ffcd00')+'</svg>'
 for(const [i,d] of days.entries()){
  const b=document.createElement('button')
  b.className='day'
  b.setAttribute('aria-label',d.d+' зачислено '+balanceLabel(d.incoming)+', списано '+balanceLabel(d.outgoing))
  const tick=document.createElement('span')
  tick.textContent=days.length===7?d.d.slice(8)+'.'+d.d.slice(5,7):i%5===0||i===29?d.d.slice(8):''
  b.append(tick)
  b.style.setProperty('--in',(98-d.incoming/max*92)/104*100+'%')
  b.style.setProperty('--out',(98-d.outgoing/max*92)/104*100+'%')
  b.onfocus=b.onmouseenter=b.onclick=()=>info(d)
  b.onblur=b.onmouseleave=()=>info()
  group.append(b)
 }
}
const labels={pending:'Ожидает',processing:'В работе',paid:'Выплачено',rejected:'Отклонена',cancelled:'Отменена'}
async function queue(client,box,valid,all){
 box.innerHTML='<div class="work-heading"><h2>'+icon('withdrawals')+(all?'Заявки на вывод':'Последние заявки на вывод')+'</h2>'+(all?'<select aria-label="Статус"><option value="">Все статусы</option>'+Object.entries(labels).map(([v,l])=>'<option value="'+v+'">'+l+'</option>').join('')+'</select>':'<a href="#withdrawals">Все '+icon('right')+'</a>')+'</div><div class="scroll"><table><thead><tr><th>Пользователь</th><th>Сумма</th><th>Способ</th><th>Дата</th><th>Статус</th></tr></thead><tbody></tbody></table></div><div class="zero"></div><div class="pager"></div>'
 const filter=box.querySelector('select'),body=box.querySelector('tbody'),empty=box.querySelector('.zero'),pager=box.querySelector('.pager')
 let seq=0
 async function load(page){
  const n=++seq,size=all?20:5
  let query=client.from('shadrop_withdrawals').select('id,telegram_id,amount_thirds,method,created_at,status,shadrop_players(first_name,username,photo_url)').order('created_at',{ascending:false}).order('id',{ascending:false})
  if(filter?.value)query=query.eq('status',filter.value)
  const {data,error}=await query.range(page*size,(page+1)*size)
  if(!valid()||seq!==n)return
  body.replaceChildren();pager.replaceChildren()
  empty.hidden=!!data?.length
  empty.innerHTML=icon('empty')+(error?'Не удалось загрузить заявки':'Заявок пока нет')
  if(error)return
  for(const item of data.slice(0,size)){
   const tr=body.insertRow(),link=document.createElement('a')
   tr.tabIndex=0
   tr.onclick=e=>{if(!e.target.closest('a'))details({...item,...item.shadrop_players,ref:'W'+item.id,kind:'withdrawal',amount:-item.amount_thirds,category:'out'})}
   tr.onkeydown=e=>{if(e.key==='Enter'&&e.target===tr)tr.click()}
   link.href='#users/'+item.telegram_id
   link.textContent=item.shadrop_players?.first_name||item.telegram_id
   tr.insertCell().append(link)
   for(const v of [balanceLabel(item.amount_thirds),item.method,new Date(item.created_at).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:'short'})])tr.insertCell().textContent=v
   const tag=document.createElement('span')
   tag.textContent=labels[item.status];tag.className='badge '+item.status
   tr.insertCell().append(tag)
  }
  if(all)for(const [ok,title,index] of [[page>0,'Назад',page-1],[data.length>size,'Далее',page+1]]){
   if(!ok)continue
   const b=document.createElement('button');b.textContent=title;b.onclick=()=>load(index);pager.append(b)
  }
 }
 if(filter)filter.onchange=()=>load(0)
 await load(0)
}
export async function overview(client,valid,all){
 const root=document.getElementById('ops')
 root.hidden=false
 const box=document.createElement('div')
 box.className='work-card requests'
 if(all){root.append(box);return queue(client,box,valid,true)}
 const {data,error}=await client.rpc('shadrop_overview')
 if(!valid())return
 if(error||!data)throw Error()
 root.innerHTML='<div class="kpis">'+metrics(data)+'</div><div class="work-row"><div class="work-card activity"><div class="work-heading"><h2>'+icon('chart')+'Финансовая активность</h2><select aria-label="Период"><option value="7">7 дней</option><option value="30">30 дней</option></select></div><div class="keys"><span>Зачисления</span><span>Списания</span></div><div class="plot"></div><div class="legend"></div></div><div class="work-card active"><h2>Активные</h2>'+
 [['withdrawals','Заявки на вывод',data.requests],['support','Обращения поддержки',data.tickets]].map(([key,title,count])=>'<a href="#'+key+'">'+icon(key)+title+'<b>'+count+'</b>'+icon('right')+'</a>').join('')+'</div></div>'
 root.append(box)
 const select=root.querySelector('select')
 select.onchange=()=>graph(root,data.days.slice(-Number(select.value)))
 select.onchange()
 await queue(client,box,valid,false)
}
