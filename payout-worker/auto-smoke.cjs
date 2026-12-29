const assert=require('node:assert/strict');
const {tick,client}=require('./gram-worker.cjs');
const {WalletContractV5R1,Cell,loadMessage}=require('@ton/ton');
const {keyPairFromSeed}=require('@ton/crypto');
(async()=>{
 const keys=keyPairFromSeed(require('crypto').randomBytes(32));
 const wallet=WalletContractV5R1.create({workchain:0,publicKey:keys.publicKey});
 const fake={wallet,keys,token:'fake'},job={id:1,recipient:'0:'+'a'.repeat(64),sender:wallet.address.toRawString(),nano:200000000,memo:'SD-'+require('crypto').randomUUID()};
 let sent=0,claimed=false,deployed=false;
 client.getContractState=async()=>({state:'uninitialized',balance:300000000n});
 client.sendFile=async boc=>{assert(claimed);const m=loadMessage(Cell.fromBoc(boc)[0].beginParse());assert.equal(!!m.init,!deployed);assert(m.info.dest.equals(wallet.address));sent++};
 global.fetch=async(_,opt)=>{const a=JSON.parse(opt.body);if(claimed)return Response.json(null);if(a.take_id===1)claimed=true;return Response.json(job)};
 await tick(fake);await tick(fake);assert.equal(sent,1);console.log('offline W5 deployment and duplicate prevention OK');
 deployed=true;claimed=false;
 let reads=0;
 client.getContractState=async()=>({state:'active',balance:300000000n});
 client.runMethod=async(a,name)=>{assert(a.equals(wallet.address));assert.equal(name,'seqno');reads++;return {stack:{readNumber:()=>3}}};
 await tick(fake);await tick(fake);assert.equal(reads,1);assert.equal(sent,2);
 console.log('active W5 and duplicate prevention OK');
})()
