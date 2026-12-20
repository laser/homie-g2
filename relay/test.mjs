import test from 'node:test';
import assert from 'node:assert/strict';
import {handler,ask} from './server.mjs';
import http from 'node:http';

const pcm=Buffer.alloc(32000,1);
test('Responses PCM request and output extraction',async()=>{
 const answer=await ask(pcm,['Earlier answer'],'fake',async(url,options)=>{
  assert.equal(url,'https://api.openai.com/v1/responses');
  const data=JSON.parse(options.body);
  assert.equal(data.model,'gpt-6.3-astra');
  assert.equal(data.store,false);
  assert.equal(data.input[0].role,'assistant');
  const audio=data.input[1].content[0];
  assert.equal(audio.format.sample_rate,16000);
  assert.equal(audio.type,'input_audio');
  assert.equal(audio.audio_url,'data:audio/pcm;base64,'+pcm.toString('base64'));
  return Response.json({output:[{type:'reasoning'},{content:[{type:'output_text',text:'Five.'}]}]});
 });
 assert.equal(answer,'Five.');
});
test('relay authenticates, validates audio and forwards only valid requests',async t=>{
 let n=0;
 const server=http.createServer(handler('secret',()=> 'fake',async bytes=>{
   assert.deepEqual(bytes,pcm); n++; return 'answer';
 }));
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 t.after(()=>server.close());
 const submit=(data,token='secret')=>fetch('http://127.0.0.1:'+server.address().port+'/ask',{
   method:'POST',headers:{authorization:'Bearer '+token},body:JSON.stringify(data)});
 const good={audio:pcm.toString('base64'),history:[]};
 assert.equal((await submit(good,'wrong')).status,401);
 assert.equal((await submit({...good,audio:'AA=='})).status,400);
 assert.equal((await submit({...good,history:[{}]})).status,400);
 assert.deepEqual(await (await submit(good)).json(),{answer:'answer'});
 assert.equal(n,1);
});
