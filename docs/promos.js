import {confirmAction} from './dialogs.js?v=1'
import {pagination} from './pagination.js?v=1'
import {amountHTML} from './money.js?v=2'

const sources={balance:'Stars и GRAM',all:'Stars, GRAM и подарки',stars:'Stars',gram:'GRAM',nft:'Подарки'}
const labels={active:'Активен',paused:'Пауза',disabled:'Отключён',expired:'Истёк',exhausted:'Лимит исчерпан'}
const date=(v,time=false)=>new Date(v).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:time?'short':undefined})
const num=n=>n.toLocaleString('ru-RU')
function terms(c){
 const items=[]
 if(c.min_level>1)items.push('Уровень '+c.min_level+'+')
 if(c.subscribed)items.push('@shadrop_news')
 if(c.min_deposit){
  const period=c.last_days?'за '+c.last_days+' дн.':c.deposits_from?
    date(c.deposits_from)+' – '+date(Date.parse(c.deposits_until)-1):'за всё время'
  items.push(sources[c.sources]+' от '+num(c.min_deposit)+' ★ '+period)
 }
 items.push(c.expires_at?'До '+date(c.expires_at,true):'Без срока')
 return items.join(' · ')
}

function createForm(actionForm,valid){
 const integer='type="number" inputmode="numeric" min="1" max="2147483647" step="1"'
 const f=actionForm('Новый промокод','Одна активация на игрока.',`
  <label>Промокод<input name="code" placeholder="Например, SHADROP" minlength="4" maxlength="32" autocomplete="off" required></label>
  <div class="promo-pair">
   <label>Награда, ★<input name="stars" ${integer} required></label>
   <label>Активаций<input name="limit" ${integer} required></label>
  </div>
  <p class="promo-budget" aria-live="polite"></p>
  <label>Действует до · необязательно<input name="expires_at" type="datetime-local"></label>
  <fieldset><legend>Условия</legend>
   <label class="promo-toggle"><input type="checkbox" name="subscribed">Подписка на @shadrop_news</label>
   <p class="promo-help" hidden>Для проверки добавь @shadrop_bot в администраторы канала.</p>
   <div class="promo-pair">
    <label>Уровень от<input name="min_level" type="number" inputmode="numeric" min="1" max="999" placeholder="Любой"></label>
    <label>Пополнения от, ★<input name="min_deposit" ${integer} placeholder="Без условия"></label>
   </div>
   <div class="promo-deposits" hidden>
    <label>Учитывать<select name="sources">${Object.entries(sources).map(([v,s])=>'<option value="'+v+'">'+s+'</option>').join('')}</select></label>
    <label>Период пополнений<select name="period"><option value="all">За всё время</option><option value="recent">За последние дни</option><option value="range">Выбрать даты</option></select></label>
    <label class="promo-days" hidden>Количество дней<input name="last_days" type="number" min="1" max="365000" inputmode="numeric" value="7"></label>
    <div class="promo-pair promo-range" hidden>
     <label>С<input type="date" name="start"></label>
     <label>По включительно<input type="date" name="end"></label>
    </div>
   </div>
  </fieldset>`,async v=>{
   const code=v.code.trim().toUpperCase()
   if(!/^[A-Z0-9_-]{4,32}$/.test(code))throw Error('Нужно 4–32 символа. Подойдут латинские буквы, цифры, дефис и подчёркивание.')
   const p={code,stars:Number(v.stars),limit:Number(v.limit),min_level:Number(v.min_level)||1,subscribed:!!v.subscribed,min_deposit:Number(v.min_deposit)||0}
   const cost=p.stars*p.limit
   if(!Number.isSafeInteger(cost))throw Error('Слишком большая сумма наград.')
   if(v.expires_at){
    if(!(Date.parse(v.expires_at)>Date.now()))throw Error('Укажи будущую дату окончания.')
    p.expires_at=new Date(v.expires_at).toISOString()
   }
   if(p.min_deposit){
    p.sources=v.sources
    if(v.period==='recent')p.last_days=Number(v.last_days)
    if(v.period==='range'){
     if(!v.start||!v.end||v.start>v.end)throw Error('Проверь период пополнений.')
     const start=new Date(v.start+'T00:00'),end=new Date(v.end+'T00:00')
     if(p.expires_at&&start>=new Date(p.expires_at))throw Error('Период пополнений начинается после окончания промокода.')
     end.setDate(end.getDate()+1)
     p.deposits_from=start.toISOString()
     p.deposits_until=end.toISOString()
    }
   }
   const ok=await confirmAction('Создать '+code+'?',num(p.stars)+' ★ × '+num(p.limit)+' · Всего до '+num(cost)+' ★\n'+terms(p),'Создать')
   return ok&&valid()?{action:'createPromo',payload:p}:null
  })
 f.classList.add('promo-form')
 f.querySelector('.primary').textContent='Продолжить'
 const field=name=>f.elements.namedItem(name)
 function update(){
  const cost=Number(field('stars').value)*Number(field('limit').value)
  const budget=f.querySelector('.promo-budget')
  budget.textContent=cost>0&&Number.isSafeInteger(cost)?'До '+num(cost)+' ★ за все активации':''
  f.querySelector('.promo-help').hidden=!field('subscribed').checked
  const deposits=Number(field('min_deposit').value)>0
  const period=field('period').value
  for(const [cls,visible] of [['deposits',deposits],['days',deposits&&period==='recent'],['range',deposits&&period==='range']]){
   const group=f.querySelector('.promo-'+cls)
   group.hidden=!visible
   for(const input of group.querySelectorAll('input,select')){
    input.disabled=!visible
    input.required=visible
   }
  }
 }
 f.oninput=update
 update()
}

export async function promos(client,root,valid,actionForm){
 root.hidden=false
 root.innerHTML=`<div class="promo-admin">
  <div class="promo-bar"><div class="promo-totals"></div><button type="button" class="primary">+ Создать промокод</button></div>
  <div role="status"></div><div class="promo-list"></div></div>`
 const box=root.firstElementChild,list=box.querySelector('.promo-list'),notice=box.querySelector('[role=status]')
 box.querySelector('.primary').onclick=()=>createForm(actionForm,valid)
 const pager=pagination(box,load)
 let seq=0
 async function change(c,op){
  const pause=op==='pause',disable=op==='disable'
  const title=disable?'Отключить':pause?'Приостановить':'Возобновить'
  const note=disable?'Включить код снова будет нельзя. Начисленные награды сохранятся.':pause?'Код можно будет снова включить.':'Игроки снова смогут получить награду.'
  if(!await confirmAction(title+' '+c.code+'?',note,title,{danger:disable})||!valid())return
  const {data,error}=await client.rpc('shadrop_owner_promos',{op,payload:{id:c.id,state:c.state}})
  if(!valid())return
  await load(pager.index)
  if(valid()&&(error||!data?.ok))notice.textContent='Не удалось изменить код. Проверь его текущий статус.'
 }
 function item(c){
  const row=document.createElement('article')
  row.innerHTML=`<div class="promo-info"><div><button class="copy-code" title="Скопировать код"></button><span class="badge"></span></div><small></small></div>
   <div><small>Награда</small><b>${amountHTML(c.stars)}</b></div>
   <div><small>Активации</small><b></b><progress></progress></div>
   <div><small>Расходы</small><b>${amountHTML(c.spent)}</b></div><div class="promo-buttons"></div>`
  const copy=row.querySelector('button'),badge=row.querySelector('.badge')
  copy.textContent=c.code
  copy.onclick=async()=>{
   try{await navigator.clipboard.writeText(c.code);notice.textContent='Скопировано · '+c.code}
   catch{notice.textContent='Промокод · '+c.code}
  }
  badge.textContent=labels[c.status]
  if(c.status==='active')badge.classList.add('paid')
  if(c.status==='paused')badge.classList.add('pending')
  row.querySelector('small').textContent=terms(c)
  const progress=row.querySelector('progress')
  progress.max=c.activation_limit
  progress.value=c.used
  progress.setAttribute('aria-label','Активации '+c.code)
  progress.previousElementSibling.textContent=num(c.used)+' / '+num(c.activation_limit)
  if(['active','paused'].includes(c.status)){
   for(const [op,title] of [c.status==='active'?['pause','Пауза']:['resume','Включить'],['disable','Отключить']]){
    const b=document.createElement('button')
    b.textContent=title
    b.onclick=()=>change(c,op)
    row.lastElementChild.append(b)
   }
  }
  return row
 }
 async function load(index){
  const n=++seq
  notice.textContent='Загрузка…'
  const {data,error}=await client.rpc('shadrop_owner_promos',{op:'list',page_offset:index*pager.size,page_size:pager.size})
  if(!valid()||n!==seq)return
  if(error||!data){
   list.replaceChildren()
   box.querySelector('.promo-totals').replaceChildren()
   pager.hide()
   notice.textContent='Не удалось загрузить промокоды.'
   return
  }
  if(index&&!data.items.length)return load(0)
  box.querySelector('.promo-totals').innerHTML=`<div>Активных<b>${num(data.active)}</b></div>
    <div>Активаций<b>${num(data.used)}</b></div><div>Расходы<b>${amountHTML(data.spent)}</b></div>`
  notice.textContent=data.total?'':'Промокодов пока нет.'
  list.replaceChildren(...data.items.map(item))
  pager.show(index,data.total)
 }
 await load(0)
}
