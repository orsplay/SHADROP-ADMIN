import {balanceLabel} from './money.js?v=1'
import {playerHistory} from './payments.js?v=ui1'
const get=id=>document.getElementById(id)
const stamp=time=>new Date(time).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:'short'})
const usd=n=>(n/100).toLocaleString('ru-RU',{minimumFractionDigits:2,maximumFractionDigits:2})+' $'
const types={level_reward:'Награда уровня',sale:'Продажа подарка',credit:'Начисление',block:'Доступ',gift:'Подарок',status:'Статус заявки',reply:'Ответ',admin_credit:'Начисление',registered:'Регистрация',login:'Вход',deposit:'Пополнение',withdraw:'Вывод',win:'Выигрыш',stake:'Ставка'}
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
 users:['shadrop_players','telegram_id,username,first_name,balance_thirds,last_login,created_at,blocked,block_reason,photo_url','last_login','Пользователи'],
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
export async function loadPlayers(client,view,valid,owner,actionForm){
 const root=get('players')
 root.replaceChildren()
 root.hidden=!['users','gifts'].includes(view)
 if(root.hidden)return
 const selected=view==='users'&&location.hash.match(/^#users\/(\d{1,16})$/)?.[1]
 const status=get('status')
 const error=()=>{if(valid())status.textContent='Не удалось загрузить данные. Повторите позже.'}
 status.textContent='Загрузка…'
 async function listing(kind,container,uid=null,limit=15){
  const [name,columns,sort,label]=sources[kind]
  const top=node('section'),box=node('div')
  const personalList=uid&&(kind==='gifts'||kind==='tickets')
  const heading=node('h2',personalList?(kind==='gifts'?'Инвентарь игрока':'Заявки в поддержку'):label)
  if(personalList)container.classList.add('player-list')
  if(kind==='audit')container.classList.add('audit')
  top.append(heading)
  container.append(top,box)
  let seq=0,search='',timer
  const directory=!uid&&(kind==='users'||kind==='gifts')
  if(directory){
   container.classList.add('directory')
   const input=node('input')
   input.type='search'
   input.placeholder=kind==='users'?'Имя, @username или ID':'Telegram ID игрока'
   if(kind==='gifts')input.inputMode='numeric'
   input.setAttribute('aria-label',input.placeholder)
   input.maxLength=60
   input.oninput=()=>{
    clearTimeout(timer)
    seq++
    search=input.value.trim().replace(/^@/,'')
    timer=setTimeout(()=>page(0).catch(error),240)
   }
   top.append(input)
  }
  async function page(index){
   const ticket=++seq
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
   box.replaceChildren()
   if(directory)heading.replaceChildren(search?'Найдено':'Всего',node('small',(total??rows.length).toLocaleString('ru')))
   if(personalList){
    heading.replaceChildren(kind==='gifts'?'Инвентарь игрока':'Заявки в поддержку',node('small',total??rows.length))
    playerList(box,kind,rows)
   }else if(search&&!rows.length)box.append(node('p','Ничего не найдено'))
   else table(box,...fields(kind,rows))
   if(total>limit){
    const footer=node('footer')
    const prev=button('← Назад',()=>page(index-1).catch(error))
    const next=button('Далее →',()=>page(index+1).catch(error))
    prev.disabled=!index
    next.disabled=(index+1)*limit>=total
    footer.append(prev,node('span',String(index+1)+' / '+Math.ceil(total/limit)),next)
    box.append(footer)
   }
  }
  await page(0)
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
   get('title').textContent='Профиль игрока'
   const player=rows[0],info=card()
   info.classList.add('identity-card')
   info.append(button('← Все игроки',()=>location.hash='users'))
   if(!player){status.textContent='Игрок не найден';return}
   const head=node('div');head.className=player.blocked?'player-head blocked':'player-head'
   const avatar=portrait(player)
   const who=node('div')
   who.append(node('h2',player.first_name),node('p',(player.username?'@'+player.username+' · ':'')+'ID '+selected))
   head.append(avatar,who,node('span',player.blocked?'Заблокирован':'Активен'))
   info.append(head)
   if(player.blocked)info.append(node('p',player.block_reason))
   const stats=node('div');stats.className='facts'
   for(const [title,value] of [['Баланс',balanceLabel(player.balance_thirds)],['Регистрация',stamp(player.created_at)],['Последний вход',stamp(player.last_login)]]){
    const box=node('div');box.append(node('small',title),node('strong',value));stats.append(box)
   }
   info.append(stats)
   if(owner){
    const tools=node('section');tools.className='commands'
    const person=player.first_name+' · ID '+selected
    const reason='<label>Причина<input required maxlength="240" name="reason"></label>'
    const credit=button('Пополнить баланс',()=>actionForm('Пополнить баланс',person,
     '<label>Сумма в долларах<input name="amount" required inputmode="decimal" placeholder="0,00"></label>'+reason,
     data=>{
      if(!/^\d{1,7}([.,]\d{1,2})?$/.test(data.amount))throw Error('Укажите сумму с точностью до 0,01')
      const cents=Math.round(Number(data.amount.replace(',','.'))*100)
      if(cents<1||cents>100000000)throw Error('Сумма от 0,01 до 1 000 000 USD')
      if(!confirm('Начислить '+usd(cents)+' · '+person+'?'))return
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
    tools.append(credit,gift,block);info.append(tools)
   }
   const activity=card()
   activity.classList.add('personal')
   await Promise.all([playerHistory(client,valid,activity,selected,stats),...['gifts','tickets','audit'].map(k=>listing(k,card(),selected,10))])
  }else await listing(view,card())
  if(valid())status.textContent=selected?'':'Обновлено в '+new Date().toLocaleTimeString('ru')
 }catch{error()}
}
