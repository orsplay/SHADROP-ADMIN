// Both operations and game history return at most 20 rows per request.
export function pagination(container,load,state={index:0,size:10}){
 const bar=document.createElement('footer')
 bar.className='pages'
 bar.hidden=true
 bar.innerHTML=`<label>Строк на странице <select aria-label="Строк на странице"><option>5</option><option>10</option><option>20</option></select></label>
  <span role="status"></span><div role="group" aria-label="Страницы"></div>`
 container.append(bar)
 const select=bar.querySelector('select'),range=bar.querySelector('span'),links=bar.querySelector('div')
 select.value=String(state.size)
 function navigate(index){
  if(container.getBoundingClientRect().top<64)container.scrollIntoView({block:'start'})
  load(index)
 }
 select.onchange=()=>{
  const offset=state.size*state.index
  state.size=Number(select.value)
  navigate(Math.floor(offset/state.size))
 }
 function show(index,total){
  state.index=index
  bar.hidden=!total
  if(!total)return
  const size=state.size,start=index*size,last=Math.ceil(total/size)-1
  range.textContent='Показано '+(start+1)+'–'+Math.min(start+size,total)+' из '+total.toLocaleString('ru')
  const restore=links.contains(document.activeElement)
  links.replaceChildren()
  function link(page,title,side){
   const b=document.createElement('button')
   b.type='button'
   b.textContent=title
   if(side){
    b.className=side
    b.disabled=page<0||page>last
   }else{
    b.setAttribute('aria-label','Страница '+title)
    if(page===index)b.setAttribute('aria-current','page')
   }
   if(page!==index)b.onclick=()=>navigate(page)
   links.append(b)
  }
  link(index-1,'Назад','prev')
  const from=Math.max(0,Math.min(index-1,last-2)),to=Math.min(last,from+2)
  let previous=-1
  for(const page of new Set([0,from,Math.min(from+1,to),to,last])){
   if(page>previous+1)links.append('…')
   link(page,String(page+1))
   previous=page
  }
  link(index+1,'Далее','next')
  if(restore)links.querySelector('[aria-current]').focus({preventScroll:true})
 }
 return {get size(){return state.size},get index(){return state.index},show,hide(){bar.hidden=true}}
}
