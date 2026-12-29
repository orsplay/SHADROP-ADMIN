import {amountHTML,rates,numberIn} from './money.js?v=1'
const fmt=(n,d=2)=>n==null?'—':Number(n).toLocaleString('ru-RU',{maximumFractionDigits:d})
const time=t=>new Date(t).toLocaleString('ru-RU',{day:'numeric',month:'short',hour:'2-digit',minute:'2-digit'})
const ranks=['1–2','3–6','7–9','10–19','20–34','35–49','50–74','75–99','100+']
const steps=['2–6','7–19','20–49','50–99','100+']
const groups=[
 ['Рейкбэк','С начала следующих расчётных суток',[['rake','От оборота','%'],['dayCap','Лимит в сутки','★']]],
 ['Кешбэк','С начала следующей расчётной недели. Получение через неделю',[['cash','От чистых потерь','%'],['weekCap','Лимит в неделю','★']]],
 ['За друзей','Только для новых пополнений',[['ref','С пополнения','%']]],
 ['Стейкинг','Ставка для новых вкладов. Лимиты и порог сбора меняются сразу для всех',[['stake','За 24 часа','%'],['base','Начальный лимит','₽'],['step','Оборот за +1 ₽ лимита','₽'],['minimum','Забрать от','₽']]],
 ['Ежедневный бонус','При следующем получении по рангу',ranks.map((r,i)=>['daily',r+' ур.','★',i])],
 ['За новый уровень','Для всех ещё не полученных наград',steps.map((r,i)=>['levels',r+' ур.','★',i])]
]
const value=(c,[k,,,i])=>i==null?c[k]:c[k][i]
const diff=(a,b)=>groups.flatMap(([title,,fields])=>fields.filter(f=>value(a,f)!==value(b,f)).map(f=>
 '<li><span>'+title+' · '+f[1]+'</span><b>'+fmt(value(a,f))+' → '+fmt(value(b,f))+' '+f[2]+'</b></li>')).join('')

export function balances(client,root,valid,team,expanded){
 const panel=document.createElement('div')
 panel.className='work-card funds'
 panel.innerHTML=`<div class="funds-head"><h2>Балансы</h2><span role="status"></span><button type="button" aria-label="Обновить балансы"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M20 6v5h-5M20 11a8 8 0 1 0-2 7"/></svg></button></div>
  <div class="funds-values"></div>
  <details hidden><summary>Подробнее</summary><div class="funds-breakdown"></div></details>`
 const kpis=root.querySelector('.kpis')
 root.querySelector('.work-row').prepend(panel)
 const refresh=panel.querySelector('button'),status=panel.querySelector('[role=status]'),details=panel.querySelector('details')
 details.open=!!expanded
 async function load(){
  refresh.disabled=true
  status.textContent='Обновляем…'
  try{
   const [r,a,b]=await Promise.allSettled([client.rpc('shadrop_economy'),client.rpc('shadrop_asset_summary'),team({action:'stars_report'}),rates()])
   if(!valid())return
   const data=r.value?.data,assets=a.value?.data,stars=b.value?.balance,gram=assets?.balance
   const total=data?(data.players.available+data.reserved+data.payouts)/3:null
   const value=(label,n,u)=>'<div><span>'+label+'</span><b>'+amountHTML(n,u)+'</b></div>'
   panel.querySelector('.funds-values').innerHTML=value('Stars бота',stars)+value('Кошелёк GRAM',gram==null?null:gram/1e9,'GRAM')+value('Всего у игроков',total)
   const missing=[stars==null?'Stars':'',gram==null?'GRAM':'',!data?'игроки':''].filter(Boolean)
   if(numberIn(1)==='—'||numberIn(1,'GRAM')==='—')missing.push('курс')
   status.textContent=missing.length?'Нет данных · '+missing.join(', '):new Date(data.at).toLocaleTimeString('ru-RU',{hour:'2-digit',minute:'2-digit'})
   details.hidden=!data
   if(!data)return
   kpis.classList.add('funds-kpis')
   panel.querySelector('.funds-breakdown').innerHTML=`
    <div><h3>Средства проекта</h3>
     ${value('Заявки на вывод',assets?.pending==null?null:assets.pending/1e9,'GRAM')}
     <p>Остатки до выплат. Часть Stars может быть временно недоступна к выводу.</p></div>
    <div><h3>Игроки · ${fmt(data.players.count)}</h3>
     ${value('На балансах',data.players.available/3)}
     ${value('В стейкинге',data.reserved/3)}
     ${value('На выводе',data.payouts/3)}</div>
    <div><h3>Вне общей суммы</h3>
     ${value('Инвентарь · '+fmt(data.inventory.count)+' шт.',data.inventory.stars)}
     ${value('Доход от стейкинга',data.income/3000)}</div>`
  }finally{refresh.disabled=false}
 }
 refresh.onclick=load
 load()
}

export async function economy(client,root,valid){
 root.hidden=false
 root.innerHTML=`<div class="eco">
  <div class="ec-head"><a href="#settings">‹ Профиль</a><span role="status">Загружаем настройки…</span><button type="button">Обновить</button></div>
  <div class="ec-main"><div><h2>Бонусы</h2><form></form></div>
  <div class="ec-history"><h2>Изменения</h2><div class="ec-log"></div></div></div>
 </div>`
 const page=root.firstElementChild,find=s=>page.querySelector(s),form=find('form'),status=find('[role=status]'),refresh=find('button')
 let model,busy=false
 function settings(data){
  model=data
  queueMicrotask(()=>form.querySelector("[data-source-unit]")?.dispatchEvent(new Event("input",{bubbles:true})))
  const active=(idx,fields)=>{
   if(idx>1||!data.active||fields.every(f=>value(data.active,f)===value(data.config,f)))return ''
   return '<p class="ec-current">'+(idx?'За прошлую неделю':'Сегодня')+' · '+fmt(value(data.active,fields[0]))+'% до '+fmt(value(data.active,fields[1]))+' ★</p>'
  }
  form.innerHTML=groups.map(([title,note,fields],idx)=>`
    <details><summary>${title}<b>${idx<4?fmt(value(data.config,fields[0]))+'%':fmt(Math.min(...data.config[fields[0][0]]))+'–'+fmt(Math.max(...data.config[fields[0][0]]))+' ★'}</b></summary>
    ${active(idx,fields)}<p>${note}</p><div class="ec-fields">${fields.map(f=>{
      const [k,label,u,i]=f,pct=u==='%'
      return `<label>${label}<span><input type="number" ${pct?'':'data-source-unit="'+(u==='★'?'XTR':'RUB')+'"'} name="${k}.${i??''}" step="${pct?0.1:1}" min="${pct?0.1:1}" max="${pct?100:i==null?1000000:10000}" value="${value(data.config,f)}" required>${u==='★'?'<img alt="звёзд" src="./star.png">':u}</span></label>`
    }).join('')}</div></details>`).join('')+
    '<div class="ec-actions" hidden><button type="reset">Сбросить</button><button class="primary">Проверить изменения</button></div>'
  find('.ec-log').innerHTML=data.history.slice(0,-1).map((h,i)=>'<div><time>'+time(h.at)+'</time><ul>'+diff(data.history[i+1].config,h.config)+'</ul></div>').join('')||'<p>Здесь появятся последние пять изменений ставок и лимитов.</p>'
 }
 const dirty=()=>[...form.querySelectorAll('input')].some(i=>i.value!==i.defaultValue)
 form.oninput=()=>{
  const edited=dirty()
  find('.ec-actions').hidden=!edited
  refresh.disabled=edited

 }
 form.onreset=()=>{find('.ec-actions').hidden=true;refresh.disabled=false}
 form.addEventListener('invalid',e=>{e.target.closest('details').open=true},true)
 async function load(){
  if(busy||dirty())return
  busy=refresh.disabled=true
  form.inert=true
  status.textContent='Обновляем…'
  try{
   const {data,error}=await client.rpc('shadrop_economy')
   if(!valid())return
   if(error||!data)throw Error()
   settings(data)
   status.textContent='Обновлено '+time(model.at)
  }catch{status.textContent='Не удалось обновить данные'}
  finally{form.inert=false;busy=refresh.disabled=false}
 }
 refresh.onclick=load
 form.onsubmit=e=>{
  e.preventDefault()
  if(busy||!valid())return
  const c=structuredClone(model.config)
  for(const input of form.querySelectorAll('input')){
   const [k,i]=input.name.split('.')
   if(i==='')c[k]=input.valueAsNumber
   else c[k][i]=input.valueAsNumber
  }
  const changes=diff(model.config,c)
  if(!changes){form.reset();return}
  const dialog=document.createElement('dialog')
  dialog.className='ec-review'
  dialog.innerHTML='<h2>Изменить бонусы?</h2><ul>'+changes+'</ul><p role="alert"></p><div><button>Назад</button><button class="primary">Сохранить</button></div>'
  page.append(dialog)
  const [back,save]=dialog.querySelectorAll('button')
  back.onclick=()=>dialog.close()
  dialog.oncancel=e=>{if(busy)e.preventDefault()}
  dialog.onclose=()=>dialog.remove()
  save.onclick=async()=>{
   if(!valid()||busy)return
   busy=back.disabled=save.disabled=true
   try{
    const {data,error}=await client.rpc('shadrop_economy',{expected:model.revision,changes:c})
    if(!valid())return
    if(error||!data)throw error
    settings(data)
    refresh.disabled=false
    status.textContent='Сохранено '+time(data.at)
    dialog.close()
   }catch(err){
    dialog.querySelector('p').textContent=err?.message==='stale'?'Настройки уже изменились. Сбросьте правки и обновите страницу.':'Не удалось подтвердить сохранение. Проверьте историю изменений.'
   }finally{busy=back.disabled=save.disabled=false}
  }
  dialog.showModal()
 }
 await load()
}
