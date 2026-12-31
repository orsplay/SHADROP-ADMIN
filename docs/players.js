import {risks,markRisk,riskCard} from './risk.js?v=1'
import {confirmAction} from './dialogs.js?v=1'
import {pagination} from './pagination.js?v=1'
import {icon,report} from './overview.js?v=ui6'
import {balanceLabel,amountHTML,convert,rates} from './money.js?v=2'
import {playerHistory} from './payments.js?v=ui6'
const get=id=>document.getElementById(id)
const stamp=time=>new Date(time).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:'short'})
const usd=n=>(n/100).toLocaleString('ru-RU',{minimumFractionDigits:2,maximumFractionDigits:2})+' $'
const types={daily_reset:'Сброс «Подарка дня»',debit:'Списание',level_reward:'Награда уровня',sale:'Продажа подарка',credit:'Начисление',block:'Доступ',gift:'Подарок',status:'Статус заявки',reply:'Ответ',admin_credit:'Начисление',registered:'Регистрация',login:'Вход',deposit:'Пополнение',withdraw:'Вывод',win:'Выигрыш',stake:'Ставка'}
function node(tag,text){
 const x=document.createElement(tag)
 if(text!=null)x.textContent=String(text)
 return x
}
function table(container,headers,rows,empty){
 if(!rows.length){container.append(node('p',empty));return}
 const box=node('div'),t=node('table')
 box.className='scroll'
 const head=t.createTHead().insertRow()
 for(const name of headers)head.append(node('th',name))
 const body=t.createTBody()
 for(const row of rows){
  const tr=body.insertRow()
  if(row[0]?.classList?.contains('player-link')){
   tr.className='player-row'
   tr.onclick=e=>{if(!e.target.closest('button,a')&&!window.getSelection()?.toString())row[0].click()}
  }
  for(const field of row){
   const cell=tr.insertCell()
   if(field instanceof Node)cell.append(field)
   else cell.textContent=field??'—'
  }
 }
 box.append(t)
 container.append(box)
}
function button(label,fn){
 const b=node('button',label)
 b.type='button'
 b.onclick=fn
 return b
}
async function result(req){
 const {data,error,count}=await req
 if(error)throw error
 return {rows:data,total:count}
}
const sources={
 users:['shadrop_players','telegram_id,username,first_name,balance_thirds,last_login,created_at,login_count,blocked,block_reason,photo_url','last_login','Пользователи'],
 payments:['shadrop_transactions','id,telegram_id,type,amount,currency,created_at','id','Транзакции'],
 gifts:['shadrop_inventory','id,telegram_id,name,collection,image,price,acquired_at','id','Подарки'],
 audit:['shadrop_actions','telegram_id,kind,detail,created_at','created_at','Действия команды'],
 tickets:['shadrop_tickets','id,subject,status,updated_at','updated_at','Обращения'],
}
const openPlayer=id=>{location.hash='users/'+id}
export function portrait(p){
 const avatar=node('span',p.first_name?.slice(0,1)||'?')
 avatar.className='avatar'
 if(/^https:\/\/(t\.me|cdn[0-9]*\.(telegram\.org|telesco\.pe))\//i.test(p.photo_url)){
  const image=node('img')
  image.referrerPolicy='no-referrer'
  image.alt=''
  image.onerror=()=>image.remove()
  image.src=p.photo_url
  avatar.append(image)
 }
 return avatar
}
function profileLink(p){
 const b=button(p.first_name||'Игрок',()=>openPlayer(p.telegram_id))
 b.prepend(portrait(p))
 b.className='player-link';if(p.blocked)b.append(node('small','Заблокирован'))
 b.append(node('small',(p.username?'@'+p.username+' · ':'')+p.telegram_id))
 return b
}
function giftLabel(g){
 const label=node('div'),title=node('div')
 label.className='gift-label'
 if(g.image?.startsWith('catalog_export/')){
  const img=node('img')
  img.alt='';img.loading='lazy'
  img.onerror=()=>img.remove()
  img.src='https://orsplay.github.io/SHADROP/'+g.image
  label.append(img)
 }
 title.append(node('b',g.name))
 if(g.collection&&g.collection!=='SHADROP')title.append(node('small',g.collection))
 label.append(title)
 return label
}
function playerList(box,kind,rows){
 const gifts=kind==='gifts'
 if(!rows.length){box.append(node('p',gifts?'Инвентарь пуст':'Игрок пока не обращался в поддержку'));return}
 for(const item of rows){
  const line=node(gifts?'div':'a')
  line.className='player-line'
  if(gifts){
   const value=node('div')
   value.append(node('b',balanceLabel(item.price*3)),node('small','Получен '+stamp(item.acquired_at)))
   line.append(giftLabel(item),value)
  }else{
   line.href='#support/'+item.id
   const title=node('div'),status=node('div')
   title.append(node('b',item.subject),node('small','Заявка #'+item.id+' · '+stamp(item.updated_at)))
   const state=node('small',({open:'Открыта',closed:'Закрыта',progress:'В работе',waiting:'Ждём игрока'})[item.status]||item.status)
   state.className='ticket-'+item.status
   status.append(state,node('b','Открыть чат →'))
   line.append(title,status)
  }
  box.append(line)
 }
}
function fields(kind,items){
 const id=r=>button(r.telegram_id,()=>openPlayer(r.telegram_id))
 if(kind==='users')return [['Игрок','Баланс','Регистрация','Последний вход'],items.map(p=>[profileLink(p),balanceLabel(p.balance_thirds),stamp(p.created_at),stamp(p.last_login)]),'Пока нет игроков']
 if(kind==='audit')return [['Действие','Детали','Дата'],items.map(e=>[types[e.kind]||e.kind,e.detail,stamp(e.created_at)]),'Действий пока нет']
 if(kind==='gifts')return [['Telegram ID','Подарок','Цена','Получен'],items.map(g=>[id(g),giftLabel(g),balanceLabel(g.price*3),stamp(g.acquired_at)]),'Инвентарь пуст']
 return [['Telegram ID','Операция','Сумма','Дата'],items.map(t=>[id(t),types[t.type]||t.type,balanceLabel(t.amount*(t.currency==="USDT"?2:t.currency==="THIRD"?1:3)),stamp(t.created_at)]),'Пока нет транзакций']
}
export async function loadPlayers(client,view,valid,owner,actionForm,can){
 const root=get('players')
 root.replaceChildren()
 root.hidden=!['users','gifts'].includes(view)
 if(root.hidden)return
 const selected=view==='users'&&location.hash.match(/^#users\/(\d{1,16})(?:\/stats)?$/)?.[1]
 const showStats=can('payments')&&can('gifts')
 const detailed=showStats&&selected&&location.hash==='#users/'+selected+'/stats'
 const status=get('status')
 const error=()=>{if(valid())status.textContent='Не удалось загрузить данные. Повторите позже.'}
 status.textContent='Загрузка…'
 async function listing(kind,container,uid=null){
  const [name,columns,sort,label]=sources[kind]
  const top=node('section'),box=node('div')
  const personalList=uid&&(kind==='gifts'||kind==='tickets')
  const heading=node('h2',personalList?(kind==='gifts'?'Инвентарь игрока':'Заявки в поддержку'):label)
  if(personalList)container.classList.add('player-list')
  if(kind==='audit')container.classList.add('audit')
  top.append(heading)
  container.append(top,box)
  const saved=root.directoryState??={}
  const state=uid?undefined:(saved[kind]??={index:0,size:10,search:''})
  const pager=pagination(container,index=>page(index).catch(error),state)
  let seq=0,search=state?.search||'',timer
  const directory=!uid&&(kind==='users'||kind==='gifts')
  if(directory){
   container.classList.add('directory')
   const input=node('input')
   input.type='search'
   input.value=search
   input.placeholder=kind==='users'?'Имя, @username или ID':'Telegram ID игрока'
   if(kind==='gifts')input.inputMode='numeric'
   input.setAttribute('aria-label',input.placeholder)
   input.maxLength=60
   input.oninput=()=>{
    clearTimeout(timer)
    seq++
    search=input.value.trim().replace(/^@/,'')
    state.search=search
    state.index=0
    pager.hide()
    timer=setTimeout(()=>{if(valid())page(0).catch(error)},240)
   }
   top.append(input)
  }
  async function page(index){
   const ticket=++seq,limit=pager.size
   let request=client.from(name).select(columns,{count:'exact'}).order(sort,{ascending:false})
   if(kind==='users')request=request.order('telegram_id')
   if(uid)request=request.eq('telegram_id',uid)
   if(search){
    if(kind==='gifts'&&!/^\d{1,16}$/.test(search)){
     heading.textContent='Найдено 0'
     box.replaceChildren(node('p','Введите числовой Telegram ID'));return
    }
    if(/^\d{1,16}$/.test(search))request=request.eq('telegram_id',search)
    else{
     const safe=search.replace(/[^\p{L}\p{N} _-]/gu,'').replaceAll('_','\\_')
     if(!safe){heading.textContent='Найдено 0';box.replaceChildren(node('p','Ничего не найдено'));return}
     request=request.or('username.ilike.*'+safe+'*,first_name.ilike.*'+safe+'*')
    }
   }
   const {rows,total}=await result(request.range(index*limit,index*limit+limit-1))
   if(!valid()||ticket!==seq)return
   if(index&&!rows.length)return page(0)
   box.replaceChildren()
   if(directory)heading.replaceChildren(search?'Найдено':'Всего',node('small',(total??rows.length).toLocaleString('ru')))
   if(personalList){
    heading.replaceChildren(kind==='gifts'?'Инвентарь игрока':'Заявки в поддержку',node('small',total??rows.length))
    playerList(box,kind,rows)
   }else if(search&&!rows.length)box.append(node('p','Ничего не найдено'))
   else table(box,...fields(kind,rows))
   pager.show(index,total??rows.length)
   if(owner&&kind==='users'&&rows.length){
    const reports=await risks(client,rows.map(p=>p.telegram_id))
    if(!valid()||ticket!==seq)return
    box.querySelectorAll('.player-link').forEach((link,i)=>{
     const r=reports[rows[i].telegram_id]
     if(r?.level==='low'||r?.level==='unknown')return
     const badge=node('span')
     markRisk(badge,r)
     link.append(badge)
    })
   }
  }
  await page(pager.index)
 }
 function card(){
  const c=node('div')
  c.className='card'
  root.append(c)
  return c
 }
 try{
  if(selected){
   const {rows}=await result(client.from('shadrop_players').select(sources.users[1]).eq('telegram_id',selected))
   if(!valid())return
   get('title').textContent=detailed?'Статистика игрока':'Профиль игрока'
   const player=rows[0],info=card()
   info.classList.add('identity-card')
   const back=node('a')
   back.href=detailed?'#users/'+selected:'#users'
   back.className='profile-back'
   back.setAttribute('aria-label',detailed?'Профиль игрока':'Все игроки')
   back.innerHTML=icon('right')
   get('title').prepend(back)
   if(!player){status.textContent='Игрок не найден';return}
   const head=node('div'),who=node('div'),name=node('div')
   head.className='player-summary'
   who.className='player-name'
   name.append(node('h2',player.first_name||'Игрок'))
   const badge=node('span',player.blocked?'Заблокирован':'Активен')
   badge.className='badge '+(player.blocked?'rejected':'paid')
   name.append(badge)
   const id=button('ID '+selected,async()=>{
    try{
     await navigator.clipboard.writeText(selected)
     id.textContent='ID скопирован'
     setTimeout(()=>id.textContent='ID '+selected,1600)
    }catch{status.textContent='Скопируйте ID вручную · '+selected}
   })
   id.title='Скопировать Telegram ID'
   id.setAttribute('aria-label','Скопировать Telegram ID '+selected)
   const meta=node('p',player.username?'@'+player.username:'')
   meta.append(id)
   who.append(name,meta)
   const balance=node('div'),sum=node('strong')
   balance.className='player-balance'
   sum.innerHTML=amountHTML(player.balance_thirds==null?null:player.balance_thirds/3)
   balance.append(node('small','Баланс'),sum)
   head.append(portrait(player),who,balance)
   info.append(head)
   if(player.blocked&&player.block_reason)info.append(node('p',player.block_reason))
   const dates=node('div')
   dates.className='player-dates'
   for(const [label,value] of [['Регистрация',player.created_at],['Последний вход',player.last_login]]){
    const date=node('span',label+' ')
    date.append(node('b',value?stamp(value):'—'))
    dates.append(date)
   }
   info.append(dates)
   if(owner){
    const slot=node('div')
    info.append(slot)
    risks(client,[selected]).then(data=>{
     if(valid())slot.replaceWith(riskCard(data[selected]))
    })
   }
   if(detailed){
    const graph=node('div')
    root.append(graph)
    await Promise.all([report(graph,client,valid,selected),playerStats(root,client,valid,selected,player)])
    if(valid())status.textContent=''
    return
   }
   const open=node('a','Статистика')
   open.insertAdjacentHTML('afterbegin',icon('chart'))
   open.className='stats-link'
   open.href='#users/'+selected+'/stats'
   if(showStats)dates.append(open)
   const stats=node('div')
   stats.className='facts'
   if(owner){
    const tools=node('section');tools.className='commands'
    const person=player.first_name+' · ID '+selected
    const reason='<label>Причина<input required maxlength="240" name="reason"></label>'
    const credit=button('Пополнить баланс',()=>actionForm('Пополнить баланс',person,
     '<label>Сумма в долларах<input name="amount" required inputmode="decimal" placeholder="0,00"></label>'+reason,
     async data=>{
      if(!/^\d{1,7}([.,]\d{1,2})?$/.test(data.amount))throw Error('Укажите сумму с точностью до 0,01')
      const cents=Math.round(Number(data.amount.replace(',','.'))*100)
      if(cents<1||cents>100000000)throw Error('Сумма от 0,01 до 1 000 000 USD')
      if(!await confirmAction('Начислить '+usd(cents)+'?',person,'Начислить'))return
      return {action:'credit',player:selected,cents,reason:data.reason}
     }))
    credit.className='primary'
    const gift=button('Выдать подарок',async()=>{
     try{
      const {rows}=await result(client.from('shadrop_gift_catalog').select('code,name,price').order('price'))
      if(!valid())return
      const form=actionForm('Выдать подарок',person,'<label>В инвентарь SHADROP<select name="code" required></select></label><label>Комментарий<input name="reason" maxlength="240"></label>',data=>({action:'gift',player:selected,...data}))
      for(const row of rows)form.elements.code.add(new Option(row.name+' · '+balanceLabel(row.price*3),row.code))
     }catch{error()}
    })
    const label=player.blocked?'Разблокировать':'Заблокировать'
    const block=button(label,()=>actionForm(label,person,player.blocked?'':reason.replace('Причина','Причина для игрока'),data=>({action:'block',player:selected,blocked:!player.blocked,reason:data.reason||''})))
    block.className='danger'
    credit.prepend(document.createTextNode('+ '))
    gift.insertAdjacentHTML('afterbegin',icon('gifts'))
    const debit=button('Списать',async()=>{
     debit.disabled=true
     try{await rates()}finally{debit.disabled=false}
     if(!valid())return
     const unit=get('unit').value
     const unitsPerThird=convert(1/3)
     if(!unitsPerThird){status.textContent='Курс недоступен. Выбери другую валюту.';return}
     const available=player.balance_thirds
     const code={USD:'USD',XTR:'Stars',RUB:'₽',GRAM:'GRAM'}[unit]
     const form=actionForm('Списать с баланса',person,
      '<label>Сумма в '+code+'<input name="amount" inputmode="decimal" maxlength="20" placeholder="0" required></label><p class="debit-preview"></p>'+reason,
      async data=>{
       const amount=parse(data.amount)
       if(!data.reason.trim())throw Error('Укажи причину списания')
       if(!amount)throw Error('Проверь сумму и доступный баланс')
       const format=n=>balanceLabel(n,unit)+(unit==='XTR'?'':' ('+balanceLabel(n,'XTR')+')')
       if(convert(1/3)!==unitsPerThird)throw Error('Курс устарел. Открой форму заново.')
       if(!await confirmAction('Списать '+format(amount)+'?',person+'\nОстанется '+format(available-amount)+'\n'+data.reason.trim(),'Списать',{danger:true}))return
       return {action:'debit',args:{player_id:selected,debit_thirds:amount,expected_thirds:available,reason:data.reason.trim()}}
      })
     const input=form.elements.amount,preview=form.querySelector('.debit-preview')
     form.querySelector('button.primary').textContent='Продолжить'
     const parse=value=>{
      if(!/^\d+(?:[.,]\d{1,4})?$/.test(value.trim()))return 0
      const amount=Math.round(Number(value.replace(',','.'))/unitsPerThird)
      return Number.isSafeInteger(amount)&&amount>0&&amount<=available?amount:0
     }
     input.oninput=()=>{
      const amount=parse(input.value)
      preview.textContent=amount?'К списанию '+balanceLabel(amount)+' · Останется '+balanceLabel(available-amount):'Доступно '+balanceLabel(available)
     }
     input.oninput()
    })
    debit.disabled=!player.balance_thirds
    debit.prepend(document.createTextNode('− '))
    const daily=button('Подарок дня',async()=>{
     daily.disabled=true
     try{
      const {data,error}=await client.rpc('shadrop_owner_daily_case',{player_id:selected})
      if(!valid())return
      if(error||!data)throw Error()
      if(data.available){status.textContent='«Подарок дня» уже доступен';return}
      if(!data.claim||!data.nextAt)throw Error()
      actionForm('Сбросить «Подарок дня»?',person,
       '<p>Игрок сможет открыть кейс сейчас, без ожидания до '+stamp(data.nextAt)+'. Приз выдаётся при открытии.</p>',
       ()=>({action:'daily_reset',args:{player_id:selected,expected_claim:data.claim}}))
     }catch{if(valid())status.textContent='Не удалось проверить таймер «Подарка дня».'}
     finally{daily.disabled=false}
    })
    daily.insertAdjacentHTML('afterbegin',icon('reset'))
    daily.title='Сбросить «Подарок дня»'
    daily.setAttribute('aria-label',daily.title)
    tools.append(credit,debit,gift,daily,block)
    info.append(tools)
   }
   if(showStats)info.append(stats)
   const activity=card(),tabs=node('div')
   activity.classList.add('personal')
   tabs.className='history-tabs'
   tabs.setAttribute('role','group')
   tabs.setAttribute('aria-label','История игрока')
   activity.append(tabs)
   let active
   for(const [key,title] of [['cash','Транзакции'],['game','Игры'],['gifts','Подарки'],['tickets','Обращения'],['audit','Действия команды']]){
    if(key==='cash'&&!can('payments')||key==='tickets'&&!can('support')||key==='gifts'&&!can('gifts'))continue
    const panel=node('div')
    panel.hidden=true
    panel.className='player-panel'
    const tab=button(title,async()=>{
     if(active===panel)return
     if(active)active.hidden=true
     active=panel
     panel.hidden=false
     for(const b of tabs.children)b.setAttribute('aria-pressed',String(b===tab))
     if(panel.childElementCount)return
     try{
      if(key==='cash'||key==='game')await playerHistory(client,valid,panel,selected,stats,key==='game')
      else await listing(key,panel,selected)
     }catch{panel.replaceChildren();error()}
    })
    const full=node('span',title),short=node('span',({cash:'Платежи',tickets:'Чаты',audit:'Журнал'})[key]||title)
    full.className='long'
    short.className='short'
    tab.replaceChildren(full,short)
    tab.insertAdjacentHTML('afterbegin',icon({cash:'payments',game:'game',gifts:'gifts',tickets:'support',audit:'clock'}[key]))
    tabs.append(tab)
    activity.append(panel)
   }
   await tabs.firstChild.onclick()
  }else await listing(view,card())
  if(valid())status.textContent=selected?'':'Обновлено в '+new Date().toLocaleTimeString('ru')
 }catch{error()}
}

async function playerStats(root,client,valid,uid,player){
 const {data,error}=await client.rpc('shadrop_payments',{filters:{player:uid,section:'cash'}})
 if(!valid())return
 if(error||!data?.stats)throw Error()
 const v=data.stats
 const money=n=>balanceLabel(n)
 const groups=[
  ['Средства','balance',[
   ['Пополнено',money(v.inflow)],['Выведено',money(v.outflow)],['На выводе',money(v.pending)],
   ['Пополнения минус выводы',money(v.inflow-v.outflow)],['Начислено вручную',money(v.credits)],['За уровни',money(v.rewards)]]],
  ['Апгрейды','game',[
   ['Всего игр',v.rounds],['Победы / поражения',v.wins+' / '+(v.rounds-v.wins)],
   ['Доля побед',v.rounds?(100*v.wins/v.rounds).toLocaleString('ru',{maximumFractionDigits:1})+'%':'—'],
   ['Ставки',money(v.wagered)],['Средняя ставка',v.rounds?money(v.wagered/v.rounds):'—'],['Выигрыши',money(v.won)]]],
  ['Аккаунт и подарки','gifts',[
   ['Входов',player.login_count],['Подарков',v.inventory],['Стоимость',money(v.worth)],
   ['Средняя цена',v.inventory?money(v.worth/v.inventory):'—'],['От продажи подарков',money(v.sold)]]]
 ]
 const blocks=node('div')
 blocks.className='stats-groups'
 for(const [title,key,rows] of groups){
  const block=node('div'),heading=node('h2',title)
  block.className='card'
  heading.insertAdjacentHTML('afterbegin',icon(key))
  block.append(heading)
  for(const [label,value] of rows){
   const line=node('div')
   line.append(node('span',label),node('b',value??'—'))
   block.append(line)
  }
  blocks.append(block)
 }
 root.append(node('h2','За всё время'),blocks)
}
