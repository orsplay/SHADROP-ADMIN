import {url} from './project.js?v=49968e0-1'

export const symbols={XTR:'star.png',RUB:'rub.svg',GRAM:'gramm.png',USD:'usd.svg'}
const labels={XTR:'★',RUB:'₽',GRAM:'GRAM',USD:'$'}
const selected=()=>document.getElementById('unit').value
let quote={},pending
export async function rates(){
 if(pending)return pending
 const start=Date.now()
 if(start<quote.refresh)return
 pending=(async()=>{
  try{
   const res=await fetch(url+'/functions/v1/shadrop-player?rates=1',{cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer',signal:AbortSignal.timeout(6000)})
   if(!res.ok)throw Error()
   const {tonMicro,starMicro,rub,ttl}=await res.json()
   if(starMicro!==15000)throw Error()
   const expires=start+Math.min(ttl,300000)
   quote={GRAM:Number.isSafeInteger(tonMicro)&&tonMicro>0&&expires>Date.now()?tonMicro/1e6:null,
    rubExpires:start+60000,RUB:Number.isFinite(rub)&&rub>0?1/rub:null,expires,refresh:start+Math.min(60000,Math.max(5000,ttl||0))}
  }catch{quote.refresh=start+10000}
 })()
 try{await pending}finally{pending=null}
}
function usd(code){
 if(code==='USD')return 1
 if(code==='XTR')return .015
 return Date.now()<(code==='GRAM'?quote.expires:quote.rubExpires)?quote[code]:null
}
export function convert(value,from='XTR',to=selected()){
 if(value==null||!Number.isFinite(value))return null
 let n=value
 if(from!==to){
  const source=usd(from),target=usd(to)
  if(!source||!target)return null
  n=value*source/target
 }
 return n
}
export function numberIn(value,from='XTR',to=selected()){
 const n=convert(value,from,to)
 if(n==null)return '—'
 const digits=to==='GRAM'?4:to==='XTR'?3:2
 if(n!==0&&Math.abs(n)<10**-digits)return (n<0?'−':'')+'<'+(10**-digits).toLocaleString('ru-RU',{maximumFractionDigits:digits})
 return n.toLocaleString('ru-RU',{minimumFractionDigits:digits===2?2:0,maximumFractionDigits:digits})
}
export function label(value,from='XTR',to=selected()){
 const n=numberIn(value,from,to)
 return n==='—'?n:n+' '+labels[to]
}
export const balanceLabel=(thirds,to)=>label(thirds==null?null:thirds/3,'XTR',to)
export function amountHTML(value,from='XTR'){
 const n=numberIn(value,from),unit=selected()
 return n==='—'?n:n.replace('<','&lt;')+' <img src="./'+symbols[unit]+'" alt="'+labels[unit]+'">'
}
