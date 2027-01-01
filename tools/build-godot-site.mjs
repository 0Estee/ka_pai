// Compile the same Godot project as Android in a disposable directory.
// WebGL has no access to system CJK fonts. Pin the OFL font by Git blob ID.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {gzipSync} from 'node:zlib';

process.chdir(fileURLToPath(new URL('..',import.meta.url)));
const out = 'cloudflare/assets';
const work = '.tmp/site-export';
const project = path.resolve(work,'project');
const game = path.resolve(work,'game.html');
const bin = process.env.GODOT || path.resolve('.toolchain/godot/Godot_v4.7.2-stable_win64_console.exe');
const copy = fs.copyFileSync;
fs.mkdirSync(work,{recursive:true});
function dependency(name,id) {
  const dest = '.tmp/'+name;
  if (!fs.existsSync(dest)) {
    execFileSync('curl',['-fsSL','--retry','3','-H','Accept: application/vnd.github.raw+json',
      'https://api.github.com/repos/google/fonts/git/blobs/'+id,'-o',dest+'.download'],{stdio:'inherit'});
    fs.renameSync(dest+'.download',dest);
  }
  const bytes = fs.readFileSync(dest);
  if (createHash('sha1').update('blob '+bytes.length+'\0').update(bytes).digest('hex') !== id)
    throw new Error('Invalid font dependency: '+dest);
  return dest;
}
const font = dependency('NotoSansSC.ttf','fb0637bafbcd804fe32152370a1225990745b4bc');
const license = dependency('OFL.txt','1c9f43281b8f216c5461fe9ac729afbade7724e4');
if (!process.argv.includes('--package-only')) {
  fs.rmSync(project,{recursive:true,force:true});
  fs.mkdirSync(project);
  for (const dir of ['scripts','scenes','data','assets']) {
    fs.cpSync('godot/'+dir,project+'/'+dir,{recursive:true,filter:src =>
      !['assets/cards','assets/card_art','data/parity'].includes(path.relative('godot',src).split(path.sep).join('/'))});
  }
  for (const f of ['project.godot','icon.svg','icon.svg.import']) copy('godot/'+f,project+'/'+f);
  for (const f of ['LICENSE','NOTICE']) copy(f,project+'/'+f+'.txt');
  copy(font,project+'/assets/NotoSansSC.ttf');
  copy(license,project+'/OFL.txt');
  const installTheme = () => fs.writeFileSync(project+'/assets/theme.tres',`[gd_resource type="Theme" load_steps=2 format=3]
[ext_resource type="FontFile" path="res://assets/NotoSansSC.ttf" id="1_font"]
[resource]
default_font = ExtResource("1_font")
default_font_size = 16
`);
  // Reduce transferred bytes without changing the Android source artwork.
  for (const rel of fs.readdirSync(project+'/assets',{recursive:true})) {
    if (!/\.(png|webp|jpg)\.import$/i.test(rel)) continue;
    const file = project+'/assets/'+rel;
    fs.writeFileSync(file,fs.readFileSync(file,'utf8').replace('compress/mode=0','compress/mode=1')
      .replace('compress/lossy_quality=0.7','compress/lossy_quality=0.83'));
  }
  fs.writeFileSync(project+'/export_presets.cfg',`[preset.0]
name="Web"
platform="Web"
runnable=true
export_filter="all_resources"
include_filter="LICENSE.txt,NOTICE.txt,OFL.txt,data/*.json"
exclude_filter="data/card-images.json"
export_path="../game.html"
script_export_mode=2
[preset.0.options]
variant/extensions_support=false
variant/thread_support=false
vram_texture_compression/for_desktop=true
vram_texture_compression/for_mobile=true
html/canvas_resize_policy=2
progressive_web_app/enabled=false
`);
  for (const args of [['--import'],['--export-release','Web',game]]) {
    if (args[0]==='--export-release') installTheme();
    execFileSync(bin,['--headless','--path',project,...args],{stdio:'inherit'});
  }
}
execFileSync(process.execPath,['tools/build-online.mjs'],{stdio:'inherit'});
copy(out+'/index.html',out+'/classic.html');
for (const id of ['U283','U284','U390']) {
  copy('godot/assets/card_art_redrawn/'+id+'.png',out+'/'+id+'.png');
}
copy('godot/assets/ui/royal/coin_crown.webp',out+'/coin_crown.webp');
copy('godot/assets/ui/royal/launcher.png',out+'/launcher.png');
copy(license,out+'/OFL.txt');
const manifest = {};
function pack(ext, file, step) {
  const parts = [];
  for (let i=0;i<file.length;i+=step) {
    const data = gzipSync(file.subarray(i,i+step),{level:9});
    const hash = createHash('sha256').update(data).digest('hex').slice(0,20);
    const src = ext+'-'+hash+'.bin';
    fs.writeFileSync(out+'/'+src,data);
    parts.push({src,size:data.length});
  }
  return {size:file.length,chunkSize:step,parts};
}
for (const ext of ['wasm','pck']) {
  const name = 'game.'+ext;
  const file = fs.readFileSync(work+'/'+name);
  // Keep already open 0.85.0 pages working during the transition.
  pack(ext,file,8*1024*1024);
  manifest[name]=pack(ext,file,(ext==='wasm'?2:1)*1024*1024);
}
for (const ext of ['js','audio.worklet.js','audio.position.worklet.js']) {
  copy(work+'/game.'+ext,out+'/game.'+ext);
}
const html = fs.readFileSync('cloudflare/game.html','utf8');
const fields = fs.readFileSync('cloudflare/web-fields.js','utf8');
fs.writeFileSync(out+'/index.html',html.replace('__MANIFEST__',JSON.stringify(manifest)).replace('__FIELDS__', () => fields));
console.log('Godot web package ready',fs.readdirSync(out).length,'entries');
