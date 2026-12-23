// Baut luau-studio.html: bündelt den WebGL-Preview (three.js) und setzt das Lua-Script 1:1 ein.
import { build } from 'esbuild';
import { readFileSync, writeFileSync } from 'node:fs';

const out = await build({ entryPoints: ['src/pf3d.js'], bundle: true, minify: true, format: 'iife', globalName: 'PF3D', write: false, target: 'es2020', legalComments: 'none' });
let js = out.outputFiles[0].text.replace(/<\/script/gi, '<\\/script');
const lua = readFileSync('vfx/PurpleFusion_VFX.client.lua', 'utf8');
const lua2 = readFileSync('vfx/UnlimitedVoid_Domain_VFX.client.lua', 'utf8');
const lua3 = readFileSync('vfx/Nachtbluete_VFX.client.lua', 'utf8');
for (const l of [lua, lua2, lua3]) if (/<\/script/i.test(l)) throw new Error('Lua enthält </script');

let html = readFileSync('luau-studio.html', 'utf8');
const swap = (a, b, body) => {
  const i = html.indexOf(a), j = html.indexOf(b);
  if (i < 0 || j < i) throw new Error('Marker fehlt: ' + a);
  html = html.slice(0, i + a.length) + body + html.slice(j);
};
swap('<script type="text/plain" id="code-purplefusion">', '</script><!--/LUA-->', '\n' + lua);
swap('<script type="text/plain" id="code-unlimitedvoid">', '</script><!--/LUA2-->', '\n' + lua2);
swap('<script type="text/plain" id="code-nachtbluete">', '</script><!--/LUA3-->', '\n' + lua3);
swap('<script id="pf3d-bundle">', '</script><!--/PF3D-->', '\n' + js + '\n');
writeFileSync('luau-studio.html', html);
console.log('ok', (html.length / 1024).toFixed(0) + ' KB');
