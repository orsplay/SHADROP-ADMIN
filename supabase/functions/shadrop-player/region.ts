import {v4,v6} from "./regions.ts"

// Only use the gateway's client IP. No visitor addresses are stored here.
export function regionDenied(ip:string|null):boolean|null {
  if(!ip)return null
  let key=""
  if(ip.includes(":")){
    if(!/^[a-f0-9:.]+$/i.test(ip))return null
    let parts:string[]
    try{parts=new URL("https://["+ip+"]").hostname.slice(1,-1).split("::")}
    catch{return null}
    const hex=(part:string)=>part?part.split(":").map(p=>p.padStart(4,"0")).join(""):""
    key=hex(parts[0]).padEnd(32-hex(parts[1]).length,"0")+hex(parts[1])
    if(key.startsWith("00000000000000000000ffff"))key=key.slice(24)
  }else{
    const bytes=ip.split(".")
    if(bytes.length!==4||bytes.some(s=>!/^\d{1,3}$/.test(s)||Number(s)>255))return null
    key=bytes.map(b=>Number(b).toString(16).padStart(2,"0")).join("")
  }
  const n=key.length, ranges=n===8?v4:v6
  let left=0,right=ranges.length/(2*n)-1
  while(left<=right){
    const mid=(left+right)>>>1, offset=mid*2*n
    if(key<ranges.slice(offset,offset+n))right=mid-1
    else if(key>ranges.slice(offset+n,offset+2*n))left=mid+1
    else return true
  }
  return false
}
