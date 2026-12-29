import {icon} from './overview.js?v=ui5'

const types={text:'Текст',photo:'Фото',animation:'GIF',sticker:'Стикер',video:'Видео',document:'Файл'}

async function collage(files){
 if(files.length>6)throw Error('Выбери до 6 фотографий.')
 const canvas=document.createElement('canvas'),ctx=canvas.getContext('2d')
 const n=files.length
 let cols=n<=3?n:Math.floor(n/2)
 for(let i=0;i<n;i++){
  const image=await createImageBitmap(files[i]).catch(()=>null)
  if(!image)throw Error('Не удалось открыть фото. Выбери JPG, PNG или WebP.')
  try{
   if(!i){
    const aspect=image.width/image.height
    if(n===2&&aspect>1.3)cols=1
    const ratio=n===1?Math.max(.25,Math.min(4,aspect)):n===2&&cols===1?Math.min(2,aspect/2):n===2?1.6:n===3?1.8:1.15
    canvas.width=Math.min(1600,Math.round(2200*ratio))
    canvas.height=Math.round(canvas.width/ratio)
    ctx.fillStyle='#192837'
    ctx.fillRect(0,0,canvas.width,canvas.height)
   }
   const second=i>=cols
   const gap=8,w=canvas.width/(second?n-cols:cols),h=canvas.height/(n>cols?2:1)
   const scale=Math.max(w/image.width,h/image.height)
   const sw=w/scale,sh=h/scale,pad=n===1?0:gap/2
   ctx.drawImage(image,(image.width-sw)/2,(image.height-sh)/2,sw,sh,
    (second?i-cols:i)*w+pad,second?h+pad:pad,w-2*pad,h-2*pad)
  }finally{image.close()}
 }
 for(const quality of [.91,.78,.62,.48]){
  const url=canvas.toDataURL('image/jpeg',quality)
  if(url.length<=1800000&&url.startsWith('data:image/jpeg;base64,'))return url
 }
 throw Error('Фото слишком большое. Попробуй меньше изображений.')
}

export async function broadcasts(client,root,valid){
 root.hidden=false
 root.innerHTML=`<div class="bc">
 <div class="work-card bc-editor">
  <div class="bc-tabs"><button aria-pressed="true">Создать пост</button><button aria-pressed="false">Из Telegram</button></div>
  <div class="bc-compose">
   <label class="bc-upload">${icon('export')}<span>Выбрать до 6 фото</span><input type="file" accept="image/jpeg,image/png,image/webp" multiple></label>
   <button class="bc-remove" hidden>Убрать фото</button>
   <label>Текст сообщения<textarea rows="6" placeholder="Напиши сообщение игрокам…" maxlength="4096"></textarea></label>
   <small class="bc-size"></small>
  </div>
  <div class="bc-import" hidden>
   <p>Открой бота и ответь на его сообщение в течение 10 минут. Можно отправить стикер, GIF, видео, файл, фото или текст с оформлением.</p>
   <button class="bc-link">Создать ссылку</button>
   <a target="_blank" rel="noopener noreferrer" hidden>Открыть @shadrop_bot ↗</a>
   <button class="bc-fetch" hidden>Загрузить пост</button>
   <small>Ссылка одноразовая. Не пересылай её другим.</small>
  </div>
  <div class="bc-controls">
   <label>Кнопка<input class="bc-button" maxlength="64" value="Открыть SHADROP" placeholder="Без кнопки"></label>
   <label>Цвет<select><option value="success">Зелёный</option><option value="primary">Синий</option><option value="danger">Красный</option><option value="">Стандартный</option></select></label>
  </div>
  <label class="bc-target">Куда ведёт кнопка<input type="url" placeholder="SHADROP или https://t.me/…"></label>
  <button class="bc-review" disabled>Проверить рассылку</button>
  <div class="bc-status" role="status"></div>
 </div>
 <div class="work-card bc-view">
  <div class="work-heading"><h2>${icon('support')}Предпросмотр</h2><span class="bc-total"></span></div>
  <div class="bc-chat">
   <div class="bc-post">
    <img alt="Коллаж" hidden>
    <div class="bc-type" hidden></div>
    <div class="bc-copy"></div>
   </div>
   <div class="bc-action"></div>
  </div>
  <small class="bc-hint"></small>
 </div>
 <div class="work-card bc-log">
  <div class="work-heading"><h2>${icon('clock')}Последние рассылки</h2><button aria-label="Обновить историю">${icon('reset')}</button></div>
  <div class="bc-list"></div>
 </div>
 </div>`
 const find=s=>root.querySelector(s)
 const [write,tg]=root.querySelectorAll('.bc-tabs button')
 const area=find('textarea'),file=find('[type=file]'),photo=find('.bc-post img'),label=find('.bc-button')
 const color=find('select'),url=find('[type=url]'),action=find('.bc-action'),submit=find('.bc-review')
 const status=find('.bc-status'),list=find('.bc-list'),link=find('.bc-import a'),fetchPost=find('.bc-fetch')
 let telegram=false,post=null,source=null,image='',busy=false,loading=false,total=0
 const rpc=async(op,args={})=>{
  const {data,error}=await client.rpc('shadrop_owner_broadcast',{op,args})
  if(error)throw Error(error.message)
  return data
 }
 function render(){
  const text=telegram?post?.text||'':area.value.trim()
  const kind=telegram?post?.kind:image?'photo':'text'
  photo.hidden=telegram||!image
  find('.bc-type').hidden=!telegram||!kind||kind==='text'
  find('.bc-type').textContent=types[kind]||''
  find('.bc-copy').textContent=text||(!kind||kind==='text'?'Здесь появится сообщение':'')
  find('.bc-copy').hidden=!find('.bc-copy').textContent
  action.textContent=label.value.trim()
  action.hidden=find('.bc-target').hidden=color.disabled=!action.textContent
  action.dataset.color=color.value
  find('.bc-hint').textContent=telegram?'Медиа и оформление смотри в исходном сообщении в Telegram.':'Фото объединятся в одно изображение. Текст будет под ним.'
  find('.bc-remove').hidden=!image
  area.maxLength=image?1024:4096
  find('.bc-size').textContent=area.value.length+' / '+area.maxLength
  submit.disabled=busy||loading||!total||(telegram?!post:(!image&&!text)||area.value.length>area.maxLength)
 }
 function mode(isTelegram){
  telegram=isTelegram
  write.setAttribute('aria-pressed',String(!telegram))
  tg.setAttribute('aria-pressed',String(telegram))
  find('.bc-compose').hidden=telegram
  find('.bc-import').hidden=!telegram
  status.textContent=''
  render()
 }
 write.onclick=()=>mode(false)
 tg.onclick=()=>mode(true)
 for(const el of [label,area,color,url])el.oninput=()=>{status.textContent='';render()}
 function setImage(value){
  image=value
  if(image)photo.src=value
  else photo.removeAttribute('src')
  file.value=''
  render()
 }
 file.onchange=async()=>{
  if(!file.files.length)return
  loading=file.disabled=true
  const files=Array.from(file.files)
  setImage('')
  status.textContent='Подготовка фото…'
  try{setImage(await collage(files));status.textContent=''}
  catch(e){status.textContent=e.message}
  finally{loading=file.disabled=false;render()}
 }
 find('.bc-remove').onclick=()=>setImage('')
 find('.bc-link').onclick=async e=>{
  const btn=e.currentTarget
  btn.disabled=true
  post=source=null
  link.hidden=fetchPost.hidden=true
  render()
  try{
   const data=await rpc('link')
   source=data.id
   link.href='https://t.me/shadrop_bot?start=post_'+source
   link.hidden=fetchPost.hidden=false
   btn.textContent='Новая ссылка'
   status.textContent=''
  }catch{status.textContent='Не удалось создать ссылку.'}
  finally{btn.disabled=false}
 }
 fetchPost.onclick=async()=>{
  const id=source
  fetchPost.disabled=true
  try{
   const data=await rpc('import',{id})
   if(id!==source)return
   post=data
   status.textContent=data?'Пост загружен.':'Пока нет ответа. Отправь пост ответом на сообщение бота.'
   if(post)link.hidden=fetchPost.hidden=true
  }catch{status.textContent='Проверь соединение или создай новую ссылку.'}
  finally{fetchPost.disabled=false;render()}
 }
 async function history(){
  try{
   const data=await rpc('history')
   if(!valid())return
   total=data.total
   find('.bc-total').textContent='Все игроки · '+total
   list.replaceChildren()
   if(!data.items.length)list.textContent='Рассылок пока нет'
   for(const row of data.items){
    const line=document.createElement('div')
    const title=document.createElement('b'),info=document.createElement('span')
    title.textContent=row.title||types[row.kind]||'Пост'
    const waiting=row.total-row.delivered-row.failed-row.uncertain
    info.textContent=[new Date(row.sent).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:'short'}),
     'Отправлено '+row.delivered+' из '+row.total,waiting?'В очереди '+waiting:'',
     row.failed?'Не отправлено '+row.failed:'',row.uncertain?'Без подтверждения '+row.uncertain:''].filter(Boolean).join(' · ')
    line.append(title,info)
    list.append(line)
   }
   render()
  }catch{list.textContent='Не удалось загрузить историю. Попробуй обновить.'}
 }
 find('.bc-log button').onclick=history
 submit.onclick=async()=>{
  if(submit.disabled)return
  const target=label.value.trim()?url.value.trim():''
  if(target&&!/^https:\/\/t\.me\/[a-zA-Z0-9_]+([/?]\S*)?$/.test(target)){
   status.textContent='Укажи ссылку https://t.me/… или оставь поле пустым.'
   return
  }
  busy=true
  render()
  const args={button:label.value.trim(),style:color.value,target,...(telegram?{source}:{text:area.value.trim(),image:image.split(',')[1]})}
  const dlg=document.createElement('dialog')
  dlg.className='bc-confirm'
  dlg.setAttribute('aria-label','Подтверждение рассылки')
  dlg.innerHTML='<h2>Проверка рассылки</h2><div class="bc-chat"></div><p></p><div><button>Назад</button><button class="primary" disabled>Отправить всем</button></div>'
  dlg.querySelector('.bc-chat').replaceWith(find('.bc-chat').cloneNode(true))
  const [back,send]=dlg.querySelectorAll('button'),info=dlg.querySelector('p')
  back.onclick=()=>dlg.close()
  dlg.onclose=()=>{dlg.remove();busy=false;render()}
  document.body.append(dlg)
  dlg.showModal()
  info.textContent='Проверяем список игроков…'
  status.textContent=''
  let draft
  try{draft=await rpc('prepare',args)}
  catch{info.textContent='Не удалось подготовить пост. Проверь данные и срок действия черновика.';return}
  if(!valid()||!dlg.open)return
  info.textContent='Получателей — '+draft.total+'. '+(args.button?'Кнопка откроет '+(target||'SHADROP')+'. ':'')+'Отменить отправку нельзя.'
  send.disabled=false
  send.onclick=async()=>{
   if(send.disabled||!valid())return
   send.disabled=back.disabled=true
   dlg.oncancel=e=>e.preventDefault()
   try{
    await rpc('send',{id:draft.id})
    dlg.close()
    if(!valid())return
    post=source=null
    link.hidden=fetchPost.hidden=true
    area.value=''
    setImage('')
    status.textContent='Пост в очереди. Статус можно обновить в истории.'
    await history()
   }catch{
    info.textContent='Ответ не получен. Проверь историю. Повтор этой же отправки здесь не создаст копий.'
    send.textContent='Повторить отправку'
    send.disabled=back.disabled=false
    dlg.oncancel=null
   }
  }
 }
 render()
 await history()
}
