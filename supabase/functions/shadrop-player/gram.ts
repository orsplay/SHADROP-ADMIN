import { Address, beginCell } from "npm:@ton/core@0.62.0"

export function gramConfig(){
 const raw=Deno.env.get("SHADROP_GRAM_RECEIVER")||""
 if(Deno.env.get("SHADROP_GRAM_ENABLED")!=="true"||!Address.isFriendly(raw))return null
 const {address,isTestOnly}=Address.parseFriendly(raw)
 if(isTestOnly||address.workChain!==0)return null
 return {address}
}

export async function gramInvoice(db:any,key:string,cmd:any,config:NonNullable<ReturnType<typeof gramConfig>>){
 const {address}=config
 const {units,sender,nano}=cmd
 if(cmd.chain!=="-239"||typeof sender!=="string"||!/^0:[0-9a-f]{64}$/i.test(sender)||
    !Number.isSafeInteger(units)||units<1||units>10000||!Number.isSafeInteger(nano)||nano<100000000||nano>=1e14)return null
 const cell=beginCell().storeUint(0,32).storeStringTail("SHADROP:"+crypto.randomUUID()).endCell()
 const {data:id,error}=await db.rpc("shadrop_market_invoice",{
  session_key:key,sender_raw:sender.toLowerCase(),receiver_raw:address.toRawString(),units,amount_nano:nano,memo_hash:cell.hash().toString("base64")
 })
 if(error||!id)return null
 const payload=cell.toBoc().toString("base64")
 return {...(cmd.withStatus===true?{invoice:id}:{}),validUntil:Math.floor(Date.now()/1000)+300,network:"-239",from:sender,
  messages:[{address:address.toString({bounceable:false}),amount:String(nano),payload}]}
}

