'use strict';
const fs=require('node:fs'),path=require('node:path'),{execFileSync}=require('node:child_process');
const {randomBytes,createHash}=require('node:crypto');
const {mnemonicNew,mnemonicToPrivateKey}=require('@ton/crypto');
const {WalletContractV5R1}=require('@ton/ton');
const file=path.join(__dirname,'wallet.dpapi');
function protect(data,method){
 const code='Add-Type -AssemblyName System.Security; $b=[Convert]::FromBase64String([Console]::ReadLine()); [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::'+method+'($b,$null,[Security.Cryptography.DataProtectionScope]::CurrentUser))';
 const out=execFileSync(path.join(process.env.SystemRoot,'System32/WindowsPowerShell/v1.0/powershell.exe'),['-NoProfile','-NonInteractive','-Command',code],{windowsHide:true,input:data.toString('base64')+'\n',stdio:['pipe','pipe','ignore']});
 return Buffer.from(out.toString().trim(),'base64');
}
async function load(){
 const {words,token}=JSON.parse(protect(fs.readFileSync(file),'Unprotect').toString());
 const keys=await mnemonicToPrivateKey(words);
 const wallet=WalletContractV5R1.create({workchain:0,publicKey:keys.publicKey});
 return {wallet,keys,token};
}
module.exports=load;
if(require.main===module)(async()=>{
 if(!fs.existsSync(file)){
  const words=await mnemonicNew(24),token=randomBytes(32).toString('hex');
  const encrypted=protect(Buffer.from(JSON.stringify({words,token})),'Protect');
  if(encrypted.length<100)throw Error('Windows protection failed');
  fs.writeFileSync(file,encrypted,{flag:'wx'});
 }
 const {wallet,token}=await load();
 const address=wallet.address.toString({bounceable:false});
 fs.writeFileSync(path.join(__dirname,'public.json'),JSON.stringify({address,raw:wallet.address.toRawString(),digest:createHash('sha256').update(token).digest('hex')}));
 console.log(address);
})().catch(()=>{console.error('Wallet unavailable');process.exitCode=1});
