// Start manually in a separate Windows terminal. No inference or model downloads.
import http from 'node:http';
const port=Number(process.argv[2]||19441);
const id='qwen4-mtp:128k';
http.createServer(async(req,res)=>{
  for await (const chunk of req) { /* discard request, never log prompts */ }
  res.setHeader('Content-Type','application/json');
  if(req.url==='/v1/models') return res.end(JSON.stringify({data:[{id}]}));
  if(req.url==='/tokenize') return res.end('{"tokens":[1,2]}');
  if(req.url==='/v1/chat/completions') return res.end(JSON.stringify({
    id:'mock',model:id,choices:[{index:0,message:{role:'assistant',content:'STACK_MOCK_OK'},finish_reason:'stop'}]
  }));
  res.writeHead(404).end('{}');
}).listen(port,'127.0.0.1',()=>console.log('Mock ready',port));
