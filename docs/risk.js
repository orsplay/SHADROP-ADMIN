// Batch one page at a time. A failed check is never a low-risk result.
export async function risks(client,ids){
 if(!ids.length)return {}
 try{
  const {data,error}=await client.rpc('shadrop_owner_risks',{player_ids:[...new Set(ids)]})
  return error||!data?{}:data
 }catch{return {}}
}

const labels={high:'Высокий риск',medium:'Общий кошелёк',low:'Низкий риск',unknown:'Нет данных о кошельке'}
export function markRisk(tag,r,payout=false){
 const level=r?.level
 tag.className='risk-mark '+(level||'unavailable')
 tag.textContent=payout&&level==='high'?'На проверке':labels[level]||'Риск не проверен'
}

export function riskCard(r,dialog){
 const card=document.createElement('details'),head=document.createElement('summary')
 card.className='risk-card'
 const badge=document.createElement('span')
 markRisk(badge,r)
 head.append('Антифрод',badge)
 card.append(head)
 if(!r?.peers?.length){
  const text=!r?'Не удалось загрузить проверку. Открой профиль ещё раз.':
   r.level==='unknown'?'Пока нет подтверждённых пополнений или заявок на вывод GRAM.':'Совпадений с кошельками других игроков нет.'
  card.append(text)
  return card
 }
 card.open=true
 if(dialog&&r.level==='high')card.append('Автовыплата приостановлена. Проверь связанные аккаунты.')
 const list=document.createElement('ul')
 for(const peer of r.peers){
  const row=document.createElement('li'),link=document.createElement('a')
  link.textContent='ID '+peer.id
  link.href='#users/'+encodeURIComponent(peer.id)
  if(dialog)link.onclick=()=>dialog.close()
  const reasons=[peer.payout?'Один адрес вывода':'Общий кошелёк GRAM']
  if(peer.referral)reasons.push('Связь по приглашению')
  if(peer.bonuses)reasons.push('Оба получили бонусы за 7 дней')
  const description=document.createElement('span')
  description.textContent=reasons.join(' · ')
  row.append(link,description)
  list.append(row)
 }
 card.append(list)
 if(r.count>r.peers.length)card.append('Показано '+r.peers.length+' из '+r.count+' совпадений.')
 return card
}
