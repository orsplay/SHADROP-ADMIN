const get=id=>document.getElementById(id)
const stamp=time=>new Date(time).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:'short'})
const types={registered:'Регистрация',login:'Вход',deposit:'Пополнение',withdraw:'Вывод',win:'Выигрыш',stake:'Ставка'}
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
 users:['shadrop_players','telegram_id,username,first_name,balance,login_count,last_login,created_at','last_login','Пользователи'],
 payments:['shadrop_transactions','id,telegram_id,type,amount,created_at','id','Транзакции'],
 gifts:['shadrop_inventory','id,telegram_id,name,collection,price,acquired_at','id','Подарки'],
 events:['shadrop_player_events','id,telegram_id,kind,created_at','id','История входов']
}
const openPlayer=id=>{location.hash='users/'+id}
function profileLink(p){
 const b=button(p.first_name||'Игрок',()=>openPlayer(p.telegram_id))
 b.className='player-link'
 b.append(node('small',(p.username?'@'+p.username+' · ':'')+p.telegram_id))
 return b
}
function fields(kind,items){
 const id=r=>button(r.telegram_id,()=>openPlayer(r.telegram_id))
 if(kind==='users')return [['Игрок','Баланс ★','Входы','Последний вход'],items.map(p=>[profileLink(p),p.balance,p.login_count,stamp(p.last_login)]),'Пока нет игроков']
 if(kind==='events')return [['Событие','Дата'],items.map(e=>[types[e.kind]||e.kind,stamp(e.created_at)]),'История входов пуста']
 if(kind==='gifts')return [['Telegram ID','Подарок','Коллекция','Цена ★','Получен'],items.map(g=>[id(g),g.name,g.collection,g.price,stamp(g.acquired_at)]),'Инвентарь пуст']
 return [['Telegram ID','Операция','Сумма ★','Дата'],items.map(t=>[id(t),types[t.type]||t.type,t.amount,stamp(t.created_at)]),'Пока нет транзакций']
}
export async function loadPlayers(client,view,valid){
 const root=get('players')
 root.replaceChildren()
 root.hidden=!['home','users','payments','gifts'].includes(view)
 if(root.hidden)return
 const selected=view==='users'&&location.hash.match(/^#users\/(\d{1,16})$/)?.[1]
 const status=get('status')
 const error=()=>{if(valid())status.textContent='Не удалось загрузить данные. Нажмите «Обновить».'}
 status.textContent='Загрузка…'
 async function listing(kind,container,uid=null,limit=15){
  const [name,columns,sort,label]=sources[kind]
  const top=node('section'),box=node('div')
  top.append(node('h2',label))
  container.append(top,box)
  let seq=0,search='',timer
  if(kind==='users'&&view==='users'){
   const input=node('input')
   input.type='search'
   input.placeholder='Имя, @username или ID'
   input.maxLength=60
   input.oninput=()=>{
    clearTimeout(timer)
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
    if(/^\d{1,16}$/.test(search))request=request.eq('telegram_id',search)
    else{
     const safe=search.replace(/[^\p{L}\p{N} _-]/gu,'').replaceAll('_','\\_')
     if(!safe){box.replaceChildren(node('p','Ничего не найдено'));return}
     request=request.or('username.ilike.*'+safe+'*,first_name.ilike.*'+safe+'*')
    }
   }
   const {rows,total}=await result(request.range(index*limit,index*limit+limit-1))
   if(!valid()||ticket!==seq)return
   box.replaceChildren()
   table(box,...fields(kind,rows))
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
   const player=rows[0],info=card()
   info.append(button('← Все игроки',()=>location.hash='users'))
   if(!player){status.textContent='Игрок не найден';return}
   info.append(node('h2',player.first_name),node('p',(player.username?'@'+player.username+' · ':'')+'ID '+selected),
    node('p','Регистрация — '+stamp(player.created_at)+' · Последний вход — '+stamp(player.last_login)),
    node('p','Баланс — '+player.balance+' ★ · Входов — '+player.login_count))
   await Promise.all(['events','payments','gifts'].map(k=>listing(k,card(),selected,10)))
  }else if(view==='home'){
   const main=node('main')
   root.append(main)
   const counts=await Promise.all(['users','gifts','payments'].map(async k=>{
    const [name,,,label]=sources[k]
    const {total}=await result(client.from(name).select('*',{head:true,count:'exact'}))
    const c=node('aside',label)
    const a=node('a')
    a.className='metric';a.href='#'+k;a.setAttribute('aria-label',label)
    c.append(node('b',total.toLocaleString('ru')),a)
    return c
   }))
   if(!valid())return
   main.append(...counts)
   await listing('users',card(),null,6)
  }else await listing(view,card())
  if(valid())status.textContent='Обновлено в '+new Date().toLocaleTimeString('ru')
 }catch{error()}
}
