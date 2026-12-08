// node program_vh.js file.asm > program.vh: the program as DIV and rom(i) for cmod_top.v
const fs = require('fs'), E = require('../../tools/engine.js');
const p = E.assemble(fs.readFileSync(process.argv[2], 'utf8'));
if (p.errors.length) { console.error(p.errors.join('\n')); process.exit(1); }
const w = Array.from({ length: 64 }, (_, i) => p.words[i] || 0);
console.log(`// made by program_vh.js from ${process.argv[2]}; do not edit
localparam [15:0] DIV = 16'd${p.div};
function [15:0] rom(input [5:0] i);
  case (i)
${w.map((v, i) => `    6'd${i}: rom = 16'h${v.toString(16).padStart(4, '0')};`).join('\n')}
    default: rom = 16'h0000;
  endcase
endfunction`);
