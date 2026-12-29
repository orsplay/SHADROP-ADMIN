'use strict';
const fs=require('node:fs'),path=require('node:path');
const {TonClient,internal,external,beginCell,storeMessage,Address,SendMode}=require('@ton/ton');
const load=require('./gram-wallet.cjs');
const key=fs.readFileSync(path.join(__dirname,'publishable.txt'),'utf8').trim();
const rpc='https://reofdidwevzyzxnemwuh.supabase.co/rest/v1/rpc/shadrop_payout_worker';
const client=new TonClient({endpoint:'https://toncenter.com/api/v2/jsonRPC',timeout:12000});
const wait=ms=>new Promise(r=>setTimeout(r,ms));
function log(state,id=null){
 fs.writeFileSync(path.join(__dirname,'status.json'),JSON.stringify({state,id,time:new Date().toISOString()}));
}
async function request(secret_token,funds,take_id=null){
 const r=await fetch(rpc,{method:'POST',headers:{apikey:key,'Content-Type':'application/json'},redirect:'error',
  body:JSON.stringify({secret_token,funds,take_id}),signal:AbortSignal.timeout(15000)});
 if(!r.ok)throw Error('RPC');
 return r.json();
}
async function tick({wallet,keys,token}){
 const state=await client.getContractState(wallet.address);
 const funds=Number(state.balance);
 if(!Number.isSafeInteger(funds)||!['active','uninitialized'].includes(state.state))throw Error('wallet');
 const offer=await request(token,funds);
 if(!offer){log('ready');return}
 if(offer.sender!==wallet.address.toRawString()||!/^0:[0-9a-f]{64}$/.test(offer.recipient)||offer.recipient===offer.sender||
  !Number.isSafeInteger(offer.nano)||offer.nano<100000000||offer.nano+50000000>funds||!Number.isSafeInteger(offer.id)||
  !/^SD-[0-9a-f-]{36}$/.test(offer.memo))throw Error('unexpected offer');
 await wait(1400);
 // W5 getSeqno() queries account state again, immediately followed by a rate-limited RPC.
 let seqno=0;
 if(state.state==='active'){
  seqno=(await client.runMethod(wallet.address,'seqno')).stack.readNumber();
  if(!Number.isSafeInteger(seqno)||seqno<0||seqno>0xffffffff)throw Error('seqno');
  await wait(1400);
 }
 const job=await request(token,funds,offer.id);
 if(!job)return;
 for(const k of ['id','sender','recipient','nano','memo'])if(offer[k]!==job[k])throw Error('changed');
 const body=await wallet.createTransfer({seqno,secretKey:keys.secretKey,timeout:Math.floor(Date.now()/1000)+120,
  sendMode:SendMode.PAY_GAS_SEPARATELY|SendMode.IGNORE_ERRORS,
  messages:[internal({to:Address.parseRaw(job.recipient),value:BigInt(job.nano),bounce:false,body:job.memo})]});
 const message=external({to:wallet.address,init:state.state==='active'?undefined:wallet.init,body});
 const boc=beginCell().store(storeMessage(message)).endCell().toBoc();
 // The database holds the claim until the exact incoming message is confirmed.
 // Never create another transfer on timeout or on restart.
 log('sending',job.id);
 for(let i=0;i<3;i++){
  try{await client.sendFile(boc);log('sent',job.id);return}
  catch{await wait(7000)}
 }
 log('check-network',job.id);
}
async function main(){
 const account=await load();
 const expected=JSON.parse(fs.readFileSync(path.join(__dirname,'public.json'),'utf8')).address;
 if(account.wallet.address.toString({bounceable:false})!==expected)throw Error('wallet mismatch');
 for(;;){
  try{await tick(account)}catch{log('retry')}
  await wait(20000);
 }
}
if(require.main===module)main().catch(()=>{log('stopped');process.exitCode=1});
module.exports={tick,client};
