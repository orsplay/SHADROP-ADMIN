// Keep cancellation as the default. Dynamic values are always plain text.
export function confirmAction(title,message,caption,{danger=false,href}={}){
 const dialog=document.createElement('dialog')
 dialog.className='confirm-action'
 dialog.setAttribute('aria-label',title)
 dialog.innerHTML='<h2></h2><p></p><footer><button type="button" autofocus>Отмена</button></footer>'
 dialog.querySelector('h2').textContent=title
 dialog.querySelector('p').textContent=message
 dialog.querySelector('button').onclick=()=>dialog.close()
 const ok=document.createElement(href?'a':'button')
 ok.className=danger?'danger':'primary'
 ok.textContent=caption
 if(href){
  ok.href=href
  ok.target='_blank'
  ok.rel='noopener noreferrer'
 }
 ok.onclick=()=>dialog.close('confirmed')
 dialog.querySelector('footer').append(ok)
 document.body.append(dialog)
 return new Promise(resolve=>{
  dialog.onclose=()=>{
   dialog.remove()
   resolve(dialog.returnValue==='confirmed')
  }
  dialog.showModal()
 })
}
