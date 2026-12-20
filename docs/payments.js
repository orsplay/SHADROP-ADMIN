import {portrait,balanceLabel} from './players.js?v=profile2'
import {icon} from './overview.js?v=profile2'

const kinds={admin_credit:'Начисление',deposit:'Пополнение',sale:'Продажа подарка',win:'Выигрыш',stake:'Ставка',level_reward:'Награда уровня',withdrawal:'Вывод',withdraw:'Вывод',gift:'Выдача подарка',gift_win:'Выигрыш NFT',gift_stake:'Ставка подарком',gram_in:'Ввод GRAM',gram_out:'Вывод GRAM',stars_out:'Вывод звёзд',stars_in:'Ввод звёзд'}
const states={paid:'Выполнено',pending:'Ожидает',processing:'В работе',rejected:'Отклонено',cancelled:'Отменено'}
const symbols={XTR:'star.png',RUB:'rub.svg',GRAM:'gramm.png',USD:'usd.svg'}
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
 const b=el('span','cash',balanceLabel(n).split(' ').slice(0,-1).join(' '))
 const img=image('./'+symbols[unit]);img.alt=unit
 b.append(img)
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
 if(t.category==='gift'){
  if(t.image?.startsWith('catalog_export/'))m.append(image('https://orsplay.github.io/SHADROP/'+t.image))
  const caption=el('span','',t.item||'Подарок')
  if(t.collection&&t.collection!=='SHADROP'&&!(t.image?.includes('/Gift_')&&Math.abs(t.amount)<=300))caption.append(el('small','',t.collection))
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
 b.append(t.category==='gift'?'1 шт.':money(Math.abs(t.amount)))
 return b
}
export function details(t){
 const d=el('dialog','tx-detail')
 d.setAttribute('aria-label','Операция '+t.ref)
 const close=el('button','tx-close','×')
 close.setAttribute('aria-label','Закрыть')
 close.onclick=()=>d.close()
 d.append(close,el('h2','',kinds[t.kind]||t.kind),el('small','','#'+t.ref),player(t))
 for(const [label,value] of [['Способ',method(t)],['Сумма',amount(t)],['Дата',date(t.created_at)],['Статус',states[t.status]],['ID игрока',String(t.telegram_id)],['ID операции',t.hash],['Комментарий',t.note]]){
  if(!value)continue
  const line=el('div')
  line.append(el('small','',label),value)
  d.append(line)
 }
 d.querySelector('a').onclick=()=>d.close()
 d.onclose=()=>d.remove()
 document.body.append(d);d.showModal()
}
export async function payments(client,valid,root=document.getElementById('ops'),uid='',stats){
 root.hidden=false
 root.innerHTML='<div class="tx"><div class="tx-tabs"></div><div class="tx-counts"></div><div class="tx-filter"><label><svg class="work-icon" viewBox="0 0 24 24"><circle cx="10" cy="10" r="7"/><path d="m15 15 6 6"/></svg><input type="search" aria-label="Поиск операций" placeholder="Поиск по ID, @username или хешу" maxlength="100"></label></div><div class="tx-table"><div class="tx-row tx-head"><span>ID</span><span>Пользователь</span><span>Тип</span><span>Способ</span><span>Сумма</span><span>Дата и время</span><span>Статус</span></div><div class="tx-list"></div></div><div class="tx-info" role="status"></div><button class="tx-more" hidden>Показать ещё ⌄</button></div>'
 const find=s=>root.querySelector(s),more=find('.tx-more'),list=find('.tx-list'),info=find('.tx-info')
 let seq=0,timer,methods
 const filters={player:uid,section:'',tab:'',q:'',kind:'',method:'',unit:'',days:''}
 function reset(){
  clearTimeout(timer)
  load(false)
 }
 const tabs=uid?[['','Все операции'],['cash','Платежи','payments'],['games','Апгрейды','gifts'],['internal','Внутренние','balance']]:[['','Все операции'],['in','Пополнения','deposits'],['out','Выводы','withdrawals']]
 for(const [key,name,symbol] of tabs){
  const btn=el('button')
  if(symbol)btn.innerHTML=icon(symbol)
  btn.append(name)
  btn.setAttribute('aria-pressed',String(!key))
  btn.onclick=()=>{
   for(const node of find('.tx-tabs').children)node.setAttribute('aria-pressed',String(btn===node))
   filters[uid?'section':'tab']=key;reset()
  }
  find('.tx-tabs').append(btn)
 }
 function field(key,title,options){
  const select=el('select')
  select.setAttribute('aria-label',title)
  select.add(new Option(title,''))
  for(const [v,label] of Object.entries(options))select.add(new Option(label,v))
  select.onchange=()=>{filters[key]=select.value;reset()}
  find('.tx-filter').append(select)
  dropdown(select)
  return select
 }
 const external=['deposit','withdraw','withdrawal','gram_out','gram_in','stars_out','stars_in']
 field('kind','Все типы',uid?kinds:Object.fromEntries(external.map(k=>[k,kinds[k]])))
 methods=field('method','Все способы',{})
 field('unit','Все валюты',{XTR:'Stars',USD:'USD',RUB:'RUB',GRAM:'GRAM',...(uid?{NFT:'NFT'}:{})})
 field('days','Период',{1:'Сегодня',7:'7 дней',30:'30 дней',90:'90 дней'})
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
  line.onclick=e=>{if(!e.target.closest('a'))details(t)}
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
  if(stats&&data.stats&&!stats.dataset.loaded){
   const v=data.stats
   stats.dataset.loaded='1'
   for(const [title,value] of [['Пополнено',money(v.inflow)],['Выведено',money(v.outflow)],['На выводе',money(v.pending)],['Подарков',v.inventory],['Стоимость подарков',money(v.worth)],['Апгрейдов',v.rounds],['Побед',v.wins],['Доля побед',v.rounds?(100*v.wins/v.rounds).toLocaleString('ru',{maximumFractionDigits:1})+'%':'—'],['Ставки',money(v.wagered)],['Выигрыши',money(v.won)],['Начислено вручную',money(v.credits)],['Продажи подарков',money(v.sold)],['Награды',money(v.rewards)]]){
    const box=el('div'),b=el('strong')
    b.append(value);box.append(el('small','',title),b);stats.append(box)
   }
  }
  const counts=find('.tx-counts')
  counts.replaceChildren()
  for(const [key,title,value] of [['payments','Всего операций',data.total],['deposits',uid?'Зачислений':'Пополнений',data.credits],['withdrawals','Выводов',data.payouts],['balance','Общий оборот',money(data.volume)]]){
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
 await load(false)
}
