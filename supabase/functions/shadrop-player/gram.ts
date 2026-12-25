import { Address, beginCell } from "npm:@ton/core@0.62.0"

export function gramConfig(){
 const rate=100 // Internal stars per GRAM, independent of NFT market quotes.
 const raw=Deno.env.get("SHADROP_GRAM_RECEIVER")||""
 if(Deno.env.get("SHADROP_GRAM_ENABLED")!=="true"||!Address.isFriendly(raw))return null
 const {address,isTestOnly}=Address.parseFriendly(raw)
 if(isTestOnly||address.workChain!==0)return null
 return {rate,address}
}

export async function gramInvoice(db:any,key:string,cmd:any,config:NonNullable<ReturnType<typeof gramConfig>>){
 const {rate,address}=config
 const {units,sender}=cmd
 if(cmd.rate!==rate||cmd.chain!=="-239"||typeof sender!=="string"||!/^0:[0-9a-f]{64}$/i.test(sender)||
    !Number.isSafeInteger(units)||units<10||units>10000||units*1e9%rate!==0)return null
 const cell=beginCell().storeUint(0,32).storeStringTail("SHADROP:"+crypto.randomUUID()).endCell()
 const {data:id,error}=await db.rpc("shadrop_gram_invoice",{
  session_key:key,sender_raw:sender.toLowerCase(),receiver_raw:address.toRawString(),units,rate,memo_hash:cell.hash().toString("base64")
 })
 if(error||!id)return null
 const payload=cell.toBoc().toString("base64")
 return {...(cmd.withStatus===true?{invoice:id}:{}),validUntil:Math.floor(Date.now()/1000)+300,network:"-239",from:sender,
  messages:[{address:address.toString({bounceable:false}),amount:String(units*1e9/rate),payload}]}
}

