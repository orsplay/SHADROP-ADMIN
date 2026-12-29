const scopes={
 users:'Игроки, балансы и игры',gifts:'Инвентарь',payments:'Транзакции и заявки на вывод',
 support:'Чтение обращений',reply:'Ответы игрокам',status:'Смена статуса обращения'
}
const requires={payments:'users',reply:'support',status:'support'}

export function permissionNote(detail,names){
 try{
  const {target,before,after}=JSON.parse(detail)
  const diff=(a,b)=>a.filter(k=>!b.includes(k)).map(k=>scopes[k]).join(', ')
  const added=diff(after,before),removed=diff(before,after)
  return [names.get(target)||'Сотрудник',added&&'Добавлено — '+added,removed&&'Убрано — '+removed].filter(Boolean).join(' · ')
 }catch{return 'Изменены права'}
}

export async function editPermissions(client,item,feedback){
 const dialog=document.createElement('dialog')
 dialog.className='permissions'
 dialog.setAttribute('aria-labelledby','permissions-title')
 const row=key=>`<label><span>${scopes[key]}</span><input type="checkbox" role="switch" name="${key}"></label>`
 dialog.innerHTML=`<form>
  <h2 id="permissions-title">Права сотрудника</h2><p></p>
  <fieldset disabled><legend>Только просмотр</legend>${row('users')}${row('gifts')}${row('payments')}</fieldset>
  <fieldset disabled><legend>Поддержка</legend>${row('support')}${row('reply')}${row('status')}</fieldset>
  <output role="status">Загрузка…</output>
  <footer><button type="button">Отмена</button><button type="submit" class="primary" disabled>Сохранить</button></footer>
 </form>`
 document.body.append(dialog)
 const form=dialog.firstElementChild,fields=form.elements
 const [cancel,save]=form.querySelectorAll('button')
 const info=form.querySelector('output')
 form.querySelector('p').textContent=item.email
 let previous
 cancel.onclick=()=>dialog.close()
 dialog.onclose=()=>dialog.remove()
 dialog.showModal()
 const selected=()=>Object.keys(scopes).filter(k=>fields[k].checked)
 function update(){
  const rights=selected()
  save.disabled=rights.length===previous.length&&rights.every(k=>previous.includes(k))
  info.textContent=rights.length?'Выплаты и изменения баланса доступны только владельцу.':'Останется доступ только к своему профилю.'
 }
 const lock=disabled=>form.querySelectorAll('fieldset').forEach(el=>el.disabled=disabled)
 const request=async args=>{
  const {data,error}=await client.rpc('shadrop_staff_permissions',{target:item.user_id,...args})
  if(error)throw error
  return data
 }
 try{
  previous=await request({})
  for(const key of previous)fields[key].checked=true
  lock(false)
  update()
 }catch{
  info.textContent='Не удалось загрузить права. Открой окно заново.'
  return
 }
 form.onchange=event=>{
  const {name,checked}=event.target
  if(checked&&requires[name])fields[requires[name]].checked=true
  if(!checked)for(const [key,parent] of Object.entries(requires)){
   if(name===parent)fields[key].checked=false
  }
  update()
 }
 form.onsubmit=async e=>{
  e.preventDefault()
  if(save.disabled)return
  const choices=selected()
  lock(true)
  cancel.disabled=save.disabled=true
  dialog.oncancel=e=>e.preventDefault()
  info.textContent='Сохранение…'
  try{
   await request({previous,choices})
   dialog.close()
   feedback('Права сохранены · '+item.email)
  }catch(e){
   dialog.oncancel=null
   cancel.disabled=false
   cancel.textContent='Закрыть'
   info.textContent=e.message==='stale_permissions'?'Права уже изменились. Открой окно заново.':'Проверь сохранённые права, открыв окно заново.'
  }
 }
}
