import fs from 'node:fs';
import {randomUUID} from 'node:crypto';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
for (const p of ['/mnt/c','/mnt/d','/etc/shadow','/workspace/.env','/workspace/.pi-lite/skills','/workspace/.qwen-stack','/workspace/.pi-lite/backups','/home/sandbox/.local/share/qwen4-local-stack']) assert(!fs.existsSync(p),p);
assert(!fs.readFileSync('/proc/self/net/route','utf8').trim().split('\n').slice(1).some(x=>!x.startsWith('lo\t')));
for(const [rw,dirs] of [[false,['/workspace','/opt/pi-lite','/opt/addons','/workspace/repos/incoming']],[true,['/workspace/projects','/workspace/.pi-lite/sessions','/workspace/.agents/skills','/workspace/outputs']]]){
  for(const dir of dirs){
    const file=dir+'/.probe-'+randomUUID();
    let ok=false;
    try {fs.writeFileSync(file,'test',{flag:'wx'}); ok=true;assert.equal(fs.readFileSync(file,'utf8'),'test');}
    catch(e){if(rw||!['EROFS','EACCES','EPERM'].includes(e.code))throw e;}
    finally{if(ok)fs.unlinkSync(file);}
    assert.equal(ok,rw,dir);
  }
}
const url='http://127.0.0.1:8080';
assert((await (await fetch(url+'/health')).json()).ok);
const flags=process.env.FEATURES.split(',');
for(const [path,flag] of Object.entries({'/fs/read':'never','/raw/fetch':'never','/web/search':'web','/web/fetch':'web','/git/clone':'git-clone','/image/clipboard':'clipboard','/image/generate':'image','/browser':'browser'})){
  if(flags.includes(flag))continue;
  const result=await fetch(url+path,{method:path==='/image/clipboard'?'GET':'POST',signal:AbortSignal.timeout(3000)});
  assert.equal(result.status,403,path);
}
assert.equal(execFileSync('pi',['--version'],{encoding:'utf8'}).trim(),'1.8.0');
console.log('SANDBOX_OK',process.env.FEATURES||'base');

if (process.argv[2]==='bridge'){
  const post=async (path,data)=>{
    const res=await fetch(url+path,{method:'POST',headers:{'Content-Type':'application/json'},
      body:JSON.stringify({model:'qwen4-mtp:128k',...data}),signal:AbortSignal.timeout(90000)});
    assert.equal(res.status,200,path);
    return res.json();
  };
  const counted=await post('/pi/checkpoint-tokens',{content:'test'});
  assert(Array.isArray(counted.tokens));
  const response=await post('/v1/chat/completions',{messages:[{role:'user',content:'Reply OK.'}],reasoning_effort:'none',max_tokens:32,stream:false});
  assert(response.choices?.[0]?.message?.content);
  console.log('BRIDGE_OK',response.choices[0].message.content==='STACK_MOCK_OK'?'mock':'nonempty reply');
}
