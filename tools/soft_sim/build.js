const fs=require('fs');
const esc=s=>s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;');
let s=fs.readFileSync('sim.src.html','utf8');
s=s.replace('{{ENGINE}}',()=>fs.readFileSync('engine.js','utf8')).replace('{{VERILOG}}',()=>esc(fs.readFileSync('../te16_core.v','utf8')));
fs.writeFileSync('sim.html',s);console.log('built',s.length,'bytes');