// Run after build-godot-site.mjs. Exercise the shipped loader against real game bytes.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import {test} from 'node:test';

const assets = new URL('../cloudflare/assets/', import.meta.url);
const html = fs.readFileSync(new URL('index.html', assets), 'utf8');
const script = html.slice(html.lastIndexOf('<script>') + 8, html.lastIndexOf('</script>'));
const files = JSON.parse(script.match(/const files=(.*);/)[1]);

function page(network) {
  const button = {}, status = {}, meter = {firstElementChild:{style:{}}};
  const canvas = {style:{}, focus(){}};
  const nodes = {'#start':button, '#status':status, '#meter':meter, canvas};
  const received = {};
  const context = {
    console:{error(){},warn(){}}, innerHeight:850, innerWidth:390, devicePixelRatio:2,
    document:{querySelector:key=>nodes[key], body:{classList:{add(){},remove(){}}}},
    fetch:network, addEventListener(){}, clearTimeout, performance, AbortController,
    location:{reload(){assert.fail('Retry discarded the page and its verified parts')}},
    Response, TransformStream, DecompressionStream, Uint8Array,
    // Accelerate only the page's timers, leaving stream processing and fetch intact.
    setTimeout:(fn,ms)=>setTimeout(fn,Math.max(1,ms/40)),
    Engine:class {
      static isWebGLAvailable(){return true}
      async startGame(){
        for (const name of Object.keys(files)) {
          received[name] = Buffer.from(await (await context.fetch(name)).arrayBuffer());
        }
      }
    }
  };
  context.window = context;
  vm.runInNewContext(script,context);
  return {button, received};
}

function checkBytes(received) {
  for(const name of Object.keys(files)){
    const original = fs.readFileSync(new URL('../.tmp/site-export/'+name,import.meta.url));
    assert.ok(original.equals(received[name] || Buffer.alloc(0)),name+' must match the export');
  }
}
const bytes = src => fs.readFileSync(new URL(src,assets));

test('stalled headers and partial bodies retry and produce exact game files',{timeout:10000},async()=>{
  const seen = new Set();
  const {button,received} = page(async(src,{signal}={})=>{
    const data = bytes(src);
    if (!seen.has(src)) {
      seen.add(src);
      if (seen.size===1) return new Promise((_,reject)=>{
        signal?.addEventListener('abort',()=>reject(signal.reason));
      });
      if (seen.size===2) return new Response(new ReadableStream({start(c){
        c.enqueue(data.subarray(0,1024));
        signal?.addEventListener('abort',()=>c.error(signal.reason));
      }}));
      if (seen.size===3) return new Response(data.subarray(0,1024));
    }
    return new Response(data);
  });
  const guard = setTimeout(()=>{},11000);
  try { await button.onclick(); checkBytes(received); }
  finally { clearTimeout(guard); }
});

test('a delayed part gets another chance after parallel requests finish',{timeout:10000},async()=>{
  const slow=files['game.pck'].parts[0].src;
  let failures=0;
  const {button,received}=page(async src=>{
    if(src===slow && failures++<3) return new Response('',{status:503});
    return new Response(bytes(src));
  });
  await button.onclick();
  checkBytes(received);
});

test('after persistent failure the next click reuses verified parts',{timeout:10000},async()=>{
  let offline = true;
  const hits = new Map();
  const {button,received} = page(async src=>{
    hits.set(src,(hits.get(src)||0)+1);
    if(offline && src===files['game.wasm'].parts[0].src) return new Response('',{status:503});
    return new Response(bytes(src));
  });
  await button.onclick();
  assert.equal(button.disabled,false);
  assert.equal(Object.keys(received).length,0);
  offline=false;
  const complete = files['game.wasm'].parts[1].src;
  assert.equal(hits.get(complete),1);
  await button.onclick();
  assert.equal(hits.get(complete),1);
  checkBytes(received);
});
