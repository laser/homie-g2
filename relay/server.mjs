import https from 'node:https';
import {readFileSync} from 'node:fs';
import {homedir} from 'node:os';
import {timingSafeEqual} from 'node:crypto';
import {pathToFileURL} from 'node:url';

const read = name => readFileSync(homedir()+'/.config/homie-g2/'+name,'utf8').trim();
function key() {
  try {return process.env.OPENAI_API_KEY || read('openai.key')} catch {return ''}
}
export function payload(pcm, history=[]) {
  return {model:'gpt-6.3-astra', store:false, reasoning:{effort:'low'},max_output_tokens:600,
    instructions:'Answer the spoken question directly in the language of the speaker. Smart glasses display: plain text, no markdown, up to 30 words. If unclear, ask to repeat. Use earlier answers only for context.',
    input:[...history.map(content=>({role:'assistant',content})),
      {role:'user',content:[{type:'input_audio',format:{type:'audio/pcm',sample_rate:16000},
        audio_url:'data:audio/pcm;base64,'+pcm.toString('base64')}]}]};
}
export async function ask(pcm,history,apiKey,request=fetch) {
  const response=await request('https://api.openai.com/v1/responses',{method:'POST',redirect:'error',
    headers:{Authorization:'Bearer '+apiKey,'Content-Type':'application/json'},
    body:JSON.stringify(payload(pcm,history)),signal:AbortSignal.timeout(22000)});
  if(!response.ok) throw Error('API '+response.status);
  const json=await response.json();
  const answer=json.output?.flatMap(item=>item.content??[]).filter(c=>c.type==='output_text')
    .map(c=>c.text).join(' ').replace(/\s+/g,' ').trim();
  if(!answer) throw Error('No answer');
  return answer;
}
export function handler(token, getKey=key, infer=ask) {
  const secret=Buffer.from('Bearer '+token);
  let busy=false, calls=[];
  return async(req,res)=>{
    const reply=(status,body)=>{res.writeHead(status,{'Content-Type':'application/json','Cache-Control':'no-store'});res.end(JSON.stringify(body))};
    const auth=Buffer.from(req.headers.authorization??'');
    if(!token||auth.length!==secret.length||!timingSafeEqual(auth,secret)) return reply(401,{error:'Unauthorized'});
    const apiKey=getKey();
    if(req.url==='/health' && req.method==='GET') return reply(200,{ready:!!apiKey});
    if(req.url!=='/ask'||req.method!=='POST')return reply(404,{error:'Invalid route'});
    if(!apiKey)return reply(503,{error:'Key missing'});
    if(busy)return reply(409,{error:'Busy'});
    calls=calls.filter(t=>Date.now()-t<60000);
    if(calls.length>=10)return reply(429,{error:'Try later'});
    busy=true;
    try {
      let n=0,chunks=[];
      for await(const part of req){n+=part.length;if(n>750000)return reply(413,{error:'Too long'});chunks.push(part)}
      let data;
      try{data=JSON.parse(Buffer.concat(chunks))}catch{return reply(400,{error:'Bad input'})}
      if(typeof data?.audio!=='string'||!Array.isArray(data.history)||data.history.length>4||
        !data.history.every(s=>typeof s==='string'&&s.length<=2000))return reply(400,{error:'Bad input'});
      const pcm=Buffer.from(data.audio,'base64');
      if(pcm.length<6400||pcm.length>512000||pcm.length%2||pcm.toString('base64')!==data.audio)return reply(400,{error:'Bad audio'});
      calls.push(Date.now());
      const answer=await infer(pcm,data.history,apiKey);
      reply(200,{answer});
    } catch(e) {reply(502,{error:/^API \d{3}$/.test(e.message)?e.message:'API unavailable'})}
    finally{busy=false}
  }
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href){
  const host=read('ip');
  https.createServer({cert:read('server.pem'),key:read('server.key'),requestTimeout:30000},handler(read('token')))
    .listen(8743,host,()=>console.log('Homie G2 HTTPS ready on '+host+':8743'));
}
