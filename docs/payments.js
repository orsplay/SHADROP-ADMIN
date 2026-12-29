import {balanceLabel,symbols,numberIn,label as amountLabel,rates} from './money.js?v=1'
import {portrait} from './players.js?v=ui1'
import {icon} from './overview.js?v=ui1'

const kinds={gift_in:'Внос подарка',gift_out:'Вывод подарка',nft_in:'Внос NFT',nft_out:'Вывод NFT',admin_credit:'Начисление',deposit:'Пополнение',sale:'Продажа подарка',win:'Выигрыш',stake:'Ставка',level_reward:'Награда уровня',withdrawal:'Вывод',withdraw:'Вывод',gift:'Выдача подарка',gift_win:'Выигрыш NFT',gift_stake:'Ставка подарком',gram_in:'Ввод GRAM',gram_out:'Вывод GRAM',stars_out:'Вывод звёзд',stars_in:'Ввод звёзд'}
const states={paid:'Выполнено',pending:'Ожидает',processing:'В работе',rejected:'Отклонено',cancelled:'Отменено'}
const date=v=>new Date(v).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:'short'})
function el(tag,cls,text){
 const n=document.createElement(tag)
 if(cls)n.className=cls
 if(text!=null)n.textContent=text
 return n
}
function image(src){
 const img=el('img')
 img.alt='';img.src=src;img.loading='lazy'
 return img
}
function money(n){
 const unit=document.getElementById('unit').value
 const b=el('span','cash',numberIn(n/3))
 b.dataset.thirds=n
 const img=image('./'+symbols[unit]);img.alt=unit
 if(b.textContent!=='—')b.append(img)
 return b
}
export function dropdown(select){
 if(!('showPopover' in HTMLElement.prototype))return
 const wrapper=el('div','choice'),trigger=el('button','choose'),menu=el('div','choices')
 select.before(wrapper);wrapper.append(select,trigger,menu)
 select.hidden=true
 trigger.type='button'
 trigger.setAttribute('aria-label',select.getAttribute('aria-label'))
 trigger.setAttribute('aria-expanded','false')
 menu.popover='auto'
 function paint(){
  trigger.textContent=select.selectedOptions[0]?.textContent||''
  if(select.id==='unit')trigger.append(image('./'+symbols[select.value]))
 }
 paint()
 select.addEventListener('change',paint)
 menu.ontoggle=()=>trigger.setAttribute('aria-expanded',String(menu.matches(':popover-open')))
 trigger.onclick=()=>{
  menu.replaceChildren()
  for(const opt of select.options){
   const b=el('button',opt.selected?'chosen':'',opt.text)
   b.type='button'
   b.onclick=()=>{
    menu.hidePopover()
    trigger.focus({preventScroll:true})
    if(select.value!==opt.value){select.value=opt.value;select.dispatchEvent(new Event('change',{bubbles:true}))}
   }
   menu.append(b)
  }
  menu.showPopover()
  const rect=trigger.getBoundingClientRect()
  menu.style.minWidth=rect.width+'px'
  menu.style.left=Math.max(8,Math.min(rect.left,innerWidth-menu.offsetWidth-8))+'px'
  menu.style.top=Math.max(8,rect.bottom+menu.offsetHeight+12>innerHeight?rect.top-menu.offsetHeight-6:rect.bottom+6)+'px'
  menu.querySelector('.chosen')?.focus({preventScroll:true})
 }
 menu.onkeydown=e=>{
  if(['ArrowDown','ArrowUp'].includes(e.key)){
   e.preventDefault()
   const next=e.key==='ArrowDown'?e.target.nextElementSibling:e.target.previousElementSibling
   next?.focus()
  }
 }
}
function player(t){
 const a=el('a','tx-user')
 a.href='#users/'+t.telegram_id
 const name=el('span')
 name.append(el('b','',t.first_name||'Игрок'),el('small','',t.username?'@'+t.username:'ID '+t.telegram_id))
 a.append(portrait(t),name)
 return a
}
function method(t){
 const m=el('span','tx-method')
 if(t.category==='gift'||(['nft_in','nft_out'].includes(t.kind)&&t.item)){
  if(t.image?.startsWith('catalog_export/')){
   const art=image('https://shadrop.com/'+t.image)
   art.onerror=()=>art.remove()
   m.append(art)
  }
  const caption=el('span','',t.item||'Подарок')
  if(t.collection&&t.collection!=='SHADROP'&&!(t.image?.includes('/Gift_')&&Math.abs(t.amount)<=300))caption.append(el('small','',t.collection))
  m.title=[t.item,t.collection].filter(Boolean).join(' · ')
  m.append(caption)
 }else{
  const c=t.method==='STARS'?'XTR':t.method
  if(symbols[c])m.append(image('./'+symbols[c]))
  else m.innerHTML=icon('balance')
  m.append(t.method)
 }
 return m
}
function amount(t){
 const b=el('strong',t.amount<0?'negative':'positive',t.amount<0?'−':'+')
 b.append(t.kind==='nft_in'?money(Math.abs(t.amount)):t.category==='gift'||t.unit==='NFT'?(t.method?.toUpperCase()==='GIFT'?'1 подарок':'1 шт.'):money(Math.abs(t.amount)))
 return b
}
async function giftPayout(dialog,t,client,refresh){
 const panel=el('section','payout-panel')
 dialog.append(panel)
 async function run(decision){
  if(decision==='paid'&&!confirm('Подарок уже передан получателю в Telegram? Эта кнопка только закрывает заявку.'))return
  panel.replaceChildren(el('small','','Загрузка…'))
  const {data:p,error}=await client.rpc('shadrop_manage_nft',{wid:Number(t.ref.slice(1)),decision})
  if(decision!=='show')refresh()
  if(!dialog.open)return
  if(error){panel.replaceChildren(el('small','','Нет доступа или статус изменился. Обновите список.'));return}
  panel.replaceChildren(el('strong','',t.item+' · '+states[p.status]))
  const field=(title,value)=>panel.append(el('small','',title),el('code','',String(value)))
  field('Telegram ID получателя',p.recipient)
  if(p.slug)field('Исходный NFT',p.slug)
  field('Комиссия 25 Telegram Stars · ID платежа',p.charge)
  if(p.refunded||p.status==='rejected'){
   panel.append(el('small','',p.refunded?'Комиссия возвращена. Проверьте выдачу.':'Предмет недоступен. Проверьте возврат комиссии вручную.'))
   return
  }
  if(!['pending','processing'].includes(p.status))return
  const started=p.status==='processing'
  const button=el('button','approve',started?'Подтвердить передачу':'Взять в работу')
  button.onclick=()=>run(started?'paid':'approve')
  panel.append(el('small','',started?'Проверьте историю Telegram и ID получателя. Передайте подарок вручную один раз.':'Сначала возьмите заявку в работу.'),button)
 }
 await run('show')
}
async function payoutPanel(dialog,t,client,refresh){
 const panel=el('section','payout-panel'),note=el('small','','Загрузка заявки…')
 dialog.append(panel)
 panel.append(note)
 const wid=Number(t.ref.slice(1))
 async function run(decision){
  if(decision==='reject'&&!confirm('Отклонить заявку и вернуть всю сумму на баланс?'))return
  if(decision==='approve'&&!confirm('Одобрить выплату? После этого отменить резерв в панели нельзя.'))return
  panel.querySelectorAll('button').forEach(b=>b.disabled=true)
  const {data:p,error}=await client.rpc('shadrop_manage_gram',{wid,decision})
  if(decision!=='show')refresh()
  if(!dialog.open)return
  if(error){panel.replaceChildren(el('small','','Обнови список и проверь статус заявки.'));return}
  panel.replaceChildren(el('strong','',p.nano/1e9+' GRAM'+(document.getElementById('unit').value==='GRAM'?'':' (≈ '+amountLabel(p.nano/1e9,'GRAM')+')')+' · '+states[p.status]))
  const field=(title,value)=>panel.append(el('small','',title),el('code','',value))
  field('Получатель',p.address)
  function button(label,op){
   const b=el('button',op,label)
   b.type='button'
   b.onclick=()=>run(op)
   panel.append(b)
  }
  if(p.status==='pending'){
   if(p.auto)panel.append(el('small','','Ожидает автоматической отправки. Для ручной выплаты сначала отключи автоматический режим.'))
   else if(p.enabled)button('Одобрить выплату','approve')
   button('Отклонить и вернуть баланс','reject')
  }else if(p.status==='processing'&&p.automated){
   field('Кошелёк автовыплат',p.source)
   panel.append(el('small','','Автоотправка начата. До подтверждения сети не отправляй средства повторно.'))
   button('Проверить статус','show')
  }else if(p.status==='processing'){
   field('Отправить из кошелька',p.source)
   field('Обязательный комментарий',p.memo)
   const link=el('a','send-gram','Открыть Tonkeeper')
   link.href='https://app.tonkeeper.com/transfer/'+encodeURIComponent(p.address)+'?amount='+p.nano+'&text='+encodeURIComponent(p.memo)
   link.target='_blank'
   link.rel='noopener noreferrer'
   link.onclick=e=>{
    if(!confirm('Убедись, что эта заявка ещё не оплачена. Проверь адрес, сумму и комментарий в Tonkeeper.'))e.preventDefault()
    else link.remove()
   }
   panel.append(link,el('small','','После подписи дождись подтверждения сети. Не отправляй перевод повторно.'))
   button('Проверить статус','show')
  }else if(p.hash)field('Транзакция получателя',p.hash)
  if(decision==='show'&&t.status!==p.status)refresh()
  t.status=p.status
  const label=dialog.querySelector('.payout-state')
  if(label)label.textContent=states[p.status]
 }
 await run('show')
}


export function details(t,team,client,refresh){
 const d=el('dialog','tx-detail')
 d.setAttribute('aria-label','Операция '+t.ref)
 const close=el('button','tx-close','×')
 close.setAttribute('aria-label','Закрыть')
 close.onclick=()=>d.close()
 d.append(close,el('h2','',kinds[t.kind]||t.kind),el('small','','#'+t.ref),player(t))
 for(const [label,value] of [['Способ',method(t)],['Сумма',amount(t)],['Дата',date(t.created_at)],['Статус',states[t.status]],['ID игрока',String(t.telegram_id)],['ID операции',t.hash],['Комментарий',t.note]]){
  if(!value)continue
  const line=el('div')
  line.append(el('small','',label),label==='Статус'?el('span','payout-state',value):value)
  d.append(line)
 }
 if(team&&t.kind==='stars_in'&&t.hash?.startsWith('stars:')){
  const note=el('small','','Проверяем платёж…')
  d.append(note)
  team({action:'stars_report',order:t.hash.slice(6)}).then(data=>{
   note.remove()
   for(const [title,value] of [['Списано в Telegram',data.stars+' ★'+(document.getElementById('unit').value==='XTR'?'':' (≈ '+amountLabel(data.stars)+')')],['ID платежа Telegram',data.charge],['Оплата',date(data.paid)],['Возврат',data.review?'Требуется проверка':data.refunded&&date(data.refunded)]]){
    if(!value)continue
    const line=el('div')
    line.append(el('small','',title),el('span','tx-value',value))
    d.append(line)
   }
  }).catch(()=>{note.textContent='Детали Telegram недоступны'})
 }
 d.querySelector('a').onclick=()=>d.close()
 d.onclose=()=>d.remove()
 document.body.append(d);d.showModal()
 if(team&&client&&t.kind==='nft_out'&&/^W\d+$/.test(t.ref))giftPayout(d,t,client,refresh)
 if(team&&client&&t.method==='GRAM'&&/^W\d+$/.test(t.ref))payoutPanel(d,t,client,refresh)
}
function assetSummary(client,team,root,valid){
 const box=el('div','asset-summary'),bar=el('div','asset-bar'),tabs=el('div','asset-tabs')
 const refresh=el('button','asset-refresh','Обновить'),cards=el('div','tx-counts'),note=el('small')
 tabs.setAttribute('role','group')
 tabs.setAttribute('aria-label','Активы проекта')
 note.setAttribute('role','status')
 bar.append(tabs,refresh)
 box.append(bar,cards,note)
 root.append(box)
 const buttons=new Map()
 let selected='XTR',report,stars
 const format=(n,unit)=>{
  if(n==null)return '—'
  return unit==='NFT'?n.toLocaleString('ru-RU')+' шт.':amountLabel(n,unit)
 }
 for(const [unit,name] of Object.entries({XTR:'Stars',GRAM:'GRAM',NFT:'NFT'})){
  const btn=el('button')
  if(unit==='NFT')btn.innerHTML=icon('gifts')
  else btn.append(image('./'+symbols[unit]))
  btn.append(name)
  btn.onclick=async()=>{selected=unit;await rates();paint()}
  buttons.set(unit,btn)
  tabs.append(btn)
 }
 function paint(){
  for(const [unit,button] of buttons)button.setAttribute('aria-pressed',String(selected===unit))
  cards.replaceChildren()
  function metric(label,n,unit=selected){
   const card=el('div')
   card.append(el('small','',label),el('strong','',format(n,unit)))
   cards.append(card)
  }
  if(selected==='XTR'){
   const split=stars?.balance!=null&&stars.balance===stars.total
   metric('Баланс бота',stars?.balance)
   metric('К выводу',split?stars.total-stars.recent:null)
   metric('В ожидании',split?stars.recent:null)
   metric('Сегодня · UTC',stars?.today)
   note.textContent=split?'К выводу и в ожидании — оценка по сроку 21 день. Точная сумма доступна в Telegram.':'Сверь доступный баланс в Telegram.'
  }else if(selected==='NFT'){
   metric('Получено',report?.nft.received)
   metric('Зачислено',report?.nft.credited)
   metric('На проверке',report?.nft.review)
   metric('Оценка при зачислении',report?.nft.stars,'XTR')
   note.textContent='Все поступления NFT за время работы проекта. Оценка подарков зафиксирована при выдаче.'
  }else{
   const convert=n=>n==null?null:n/1e9
   metric('Баланс кошелька',convert(report?.balance))
   metric('Пополнено',convert(report?.incoming))
   metric('Выплачено',convert(report?.outgoing))
   metric('В заявках',convert(report?.pending))
   note.textContent='Операции кошелька GRAM за всё время. В заявках показана сумма в обработке.'
   if(report&&report.balance==null)note.textContent+=' Нет свежих данных о балансе кошелька.'
  }
  if(selected==='XTR'&&numberIn(1)==='—'||selected==='GRAM'&&numberIn(1,'GRAM')==='—')note.textContent='Курс временно недоступен.'
  if(selected==='XTR'?!stars:!report)note.textContent=refresh.disabled?'Загрузка…':'Нет данных. Попробуй обновить сводку.'
 }
 refresh.onclick=async()=>{
  refresh.disabled=true
  refresh.textContent='Обновляю…'
  paint()
  const [a,b]=await Promise.allSettled([team({action:'stars_report'}),client.rpc('shadrop_asset_summary'),rates()])
  if(!valid()||!box.isConnected)return
  stars=a.value
  report=b.value?.data
  refresh.textContent='Обновить'
  refresh.disabled=false
  paint()
 }
 root.addEventListener('reprice',paint)
 root.addEventListener('toggle',()=>{if(root.open&&!refresh.disabled)refresh.onclick()})
}

export function repricePayments(root){
 for(const b of root.querySelectorAll('.cash[data-thirds]'))b.replaceWith(money(Number(b.dataset.thirds)))
 root.querySelector('.ledger-summary')?.dispatchEvent(new Event('reprice'))
}
export async function payments(client,valid,root=document.getElementById('ops'),team=null){
 root.hidden=false
 root.innerHTML=`<div class="tx ledger">
  <div class="ledger-top">
   <div class="tx-tabs" role="group" aria-label="Операции"></div>
   <div class="tx-filter ledger-search"><label><svg class="work-icon" viewBox="0 0 24 24"><circle cx="10" cy="10" r="7"/><path d="m15 15 6 6"/></svg><input type="search" aria-label="Поиск операций" placeholder="ID, @имя или хеш" maxlength="100"></label></div>
   <button class="ledger-toggle" aria-expanded="false" aria-controls="tx-options"><svg viewBox="0 0 20 20" aria-hidden="true"><path d="M2 6h4m4 0h8M2 14h9m4 0h3"/><circle cx="8" cy="6" r="2"/><circle cx="13" cy="14" r="2"/></svg><span>Фильтры</span></button>
  </div>
  <div class="tx-filter ledger-options" id="tx-options" hidden><button type="button" class="ledger-clear">Сбросить</button></div>
  <details class="ledger-summary"><summary><span>Сводка</span><small></small></summary><div class="tx-counts"></div></details>
  <div class="tx-table"><div class="tx-row tx-head"><span>ID</span><span>Пользователь</span><span>Тип</span><span>Способ</span><span>Сумма</span><span>Дата и время</span><span>Статус</span></div><div class="tx-list"></div></div><div class="tx-info" role="status"></div>
  <button class="tx-more" hidden>Показать ещё ↓</button>
 </div>`
 const find=s=>root.querySelector(s),more=find('.tx-more'),list=find('.tx-list'),info=find('.tx-info')
 let seq=0,timer,methods
 const filters={tab:'',q:'',kind:'',method:'',unit:'',days:''}
 function reset(){
  clearTimeout(timer)
  load(false)
 }
 const tabs=[['','Все операции'],['in','Пополнения'],['out','Выводы']]
 for(const [key,name] of tabs){
  const btn=el('button')
  btn.append(name)
  btn.setAttribute('aria-pressed',String(!key))
  btn.onclick=()=>{
   for(const node of find('.tx-tabs').children)node.setAttribute('aria-pressed',String(btn===node))
   filters.tab=key;reset()
  }
  find('.tx-tabs').append(btn)
 }
 const options=find('.ledger-options'),toggle=find('.ledger-toggle'),clear=find('.ledger-clear')
 toggle.onclick=()=>{
  options.hidden=!options.hidden
  toggle.setAttribute('aria-expanded',String(!options.hidden))
 }
 const fields=[]
 function field(key,title,values){
  const select=el('select')
  select.setAttribute('aria-label',title)
  select.add(new Option(title,''))
  for(const [v,label] of Object.entries(values))select.add(new Option(label,v))
  select.onchange=()=>{
   filters[key]=select.value
   const count=fields.filter(f=>f.value).length
   toggle.querySelector('span').textContent=count?'Фильтры · '+count:'Фильтры'
   reset()
  }
  fields.push(select)
  clear.before(select)
  dropdown(select)
  return select
 }
 clear.onclick=()=>{
  for(const field of fields)field.value=''
  for(const key of ['unit','kind','method','days'])filters[key]=''
  for(const field of fields)field.closest('.choice')?.querySelector('.choose').replaceChildren(field.options[0].text)
  toggle.querySelector('span').textContent='Фильтры'
  reset()
 }
 const external=['gift_in','gift_out','nft_in','nft_out','deposit','withdraw','withdrawal','gram_out','gram_in','stars_out','stars_in']
 field('kind','Все типы',Object.fromEntries(external.map(k=>[k,kinds[k]])))
 methods=field('method','Все способы',{})
 field('unit','Все валюты',{XTR:'Stars',USD:'USD',RUB:'RUB',GRAM:'GRAM',NFT:'NFT'})
 field('days','Всё время',{1:'Сегодня',7:'7 дней',30:'30 дней',90:'90 дней'})
 find('input').oninput=e=>{
  filters.q=e.target.value.trim().replace(/^[@#]/,'')
  clearTimeout(timer);seq++;more.hidden=true
  timer=setTimeout(()=>{if(valid())load(false)},300)
 }
 function row(t){
  const line=el('div','tx-row'),ref=el('button','tx-id','#'+t.ref.slice(0,8))
  ref.title='#'+t.ref
  const type=el('span','tx-tag '+t.category,kinds[t.kind]||t.kind)
  const status=el('span','tx-tag '+t.status,states[t.status]||t.status)
  line.append(ref,player(t),type,method(t),amount(t),el('time','',date(t.created_at)),status)
  line.onclick=e=>{if(!e.target.closest('a'))details(t,team,client,()=>{if(valid())reset()})}
  return line
 }
 async function load(append){
  const current=++seq
  more.disabled=true;info.textContent='Загрузка…'
  if(!append){list.replaceChildren();more.hidden=true}
  const {data,error}=await client.rpc('shadrop_payments',{filters:{...filters,offset:list.childElementCount}})
  if(current!==seq||!valid())return
  more.disabled=false
  if(error||!data){info.textContent='Не удалось загрузить операции';return}
  if(methods.options.length===1)for(const m of data.methods||[])methods.add(new Option(m,m))
  find('.ledger-summary summary small').textContent='Операций · '+data.total.toLocaleString('ru')
  const counts=find('.ledger-summary>.tx-counts')
  counts.replaceChildren()
  for(const [key,title,value] of [['payments','Всего операций',data.total],['deposits','Пополнений',data.credits],['withdrawals','Выводов',data.payouts],['balance','Общий оборот',money(data.volume)]]){
   const box=el('div')
   box.innerHTML=icon(key)
   box.append(el('small','',title))
   const b=el('strong');b.append(typeof value==='number'?value.toLocaleString('ru'):value)
   box.append(b);counts.append(box)
  }
  list.append(...data.items.map(row))
  info.textContent=data.total?'':'Операций не найдено'
  more.hidden=list.childElementCount<20||list.childElementCount>=data.total
 }
 more.onclick=()=>load(true)
 if(team)assetSummary(client,team,find('.ledger-summary'),valid)
 await load(false)
}

export async function playerHistory(client,valid,root,uid,stats){
 root.innerHTML=`<div class="history-tabs"><button type="button">Транзакции</button><button type="button">История игр</button></div>
 <div class="history-list"></div><p role="status"></p><button class="history-more" hidden>Показать ещё</button>`
 const [cash,games]=root.querySelectorAll('.history-tabs button')
 const list=root.querySelector('.history-list'),out=root.querySelector('p'),more=root.querySelector('.history-more')
 let game=false,seq=0
 function asset(g,amount){
  const box=el('span','asset')
  if(g?.image?.startsWith('catalog_export/'))box.append(image('https://orsplay.github.io/SHADROP/'+g.image))
  const value=el('span')
  if(g)value.append(el('b','',g.name),el('small','',balanceLabel(amount)))
  else value.append(money(amount))
  box.append(value)
  return box
 }
 function round(r){
  const entry=el('details','round'),head=el('summary','history-row')
  const title=el('span')
  title.append(el('b','','Апгрейд'),el('small','',date(r.created_at)))
  const stake=asset(r.spent_item,r.stake)
  const target=asset(r.prize?{name:r.prize,image:r.image}:null,r.target)
  head.append(title,stake,el('span','arrow','→'),target,el('b',r.won?'positive':'negative',r.won?'Победа':'Проигрыш'))
  entry.append(head)
  const body=el('div','round-info')
  body.append(el('span','','Ставка · '+balanceLabel(r.stake)),el('span','','Выигрыш · '+balanceLabel(r.won?r.target:0)))
  if(r.collection)body.append(el('span','',r.collection))
  for(const gift of r.spent_item?.items||[])body.append(asset(gift,gift.price*3))
  body.append(el('small','','ID '+r.request))
  entry.append(body)
  return entry
 }
 function transaction(t){
  const row=el('button','history-row payment')
  const title=el('span')
  const gift=t.unit==='NFT'||/^(gift|nft)$/i.test(t.method)
  const type=t.category==='out'?'Вывод':'Пополнение'
  title.append(el('b','',type),el('small','',date(t.created_at)))
  row.append(title,gift&&t.kind!=='nft_in'?el('span','',t.item||(/nft/i.test(t.method)?'NFT':'Подарок')):method(t),amount(t),el('span','tx-tag '+t.status,states[t.status]||t.status))
  row.onclick=()=>details(t)
  return row
 }
 function summary(v){
  if(!v||stats.dataset.loaded)return
  stats.dataset.loaded='1'
  const extra=el('details','extra-stats')
  extra.append(el('summary','','Подробная статистика'))
  const grid=el('div','facts')
  extra.append(grid)
  stats.after(extra)
  for(const [label,value] of [['Пополнено',money(v.inflow)],['Выведено',money(v.outflow)],['На выводе',money(v.pending)],['Подарков',v.inventory],['Стоимость подарков',money(v.worth)],['Апгрейдов',v.rounds],['Побед',v.wins],['Проигрышей',v.rounds-v.wins],['Доля побед',v.rounds?(100*v.wins/v.rounds).toLocaleString('ru',{maximumFractionDigits:1})+'%':'—'],['Ставки',money(v.wagered)],['Выигрыши',money(v.won)],['Начислено вручную',money(v.credits)],['Продажи',money(v.sold)],['Награды',money(v.rewards)]]){
   const cell=el('div'),b=el('strong')
   b.append(value);cell.append(el('small','',label),b)
   ;(stats.children.length<6?stats:grid).append(cell)
  }
 }
 async function load(append=false){
  const current=++seq
  cash.setAttribute('aria-pressed',String(!game))
  games.setAttribute('aria-pressed',String(game))
  if(!append)list.replaceChildren()
  more.hidden=true;out.textContent='Загрузка…'
  const offset=list.childElementCount
  const {data,error}=game?await client.rpc('shadrop_game_history',{pid:uid,skip_rows:offset}):
   await client.rpc('shadrop_payments',{filters:{player:uid,section:'cash',offset}})
  if(!valid())return
  summary(data?.stats)
  if(current!==seq)return
  if(error||!data){out.textContent='Не удалось загрузить историю';return}
  list.append(...data.items.map(game?round:transaction))
  out.textContent=data.total?'':game?'Игрок ещё не играл':'Пополнений и выводов пока нет'
  more.hidden=list.childElementCount>=data.total
 }
 cash.onclick=()=>{game=false;load()}
 games.onclick=()=>{game=true;load()}
 more.onclick=()=>load(true)
 await load()
}
