#!/usr/bin/env bash
# This open-source database supports revision C only. Never use its output for B.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=fpga/tang_mega_138k/build/oss-c
mkdir -p "$out"
yosys -Q -T -l "$out/synthesis.log" -p "read_verilog src/uart_tx.v src/project.v fpga/tang_mega_138k/uart_demo.v; synth_gowin -family gw5a -nowidelut -top uart_demo -json $out/synth.json; check -assert; write_verilog -noattr $out/synth.v"
bash tools/test_uart_fpga_netlist.sh
nextpnr-himbaechel --device GW5AST-LV138PG484AC1/I0 --vopt family=GW5AST-138C \
    --vopt cst=fpga/tang_mega_138k/uart_demo.cst --freq 50 --seed 1 \
    --json "$out/synth.json" --write "$out/routed.json" \
    --report "$out/timing.json" --log "$out/nextpnr.log"
gowin_pack -d GW5AST-138C -o "$out/uart_demo_c.fs" "$out/routed.json"
sha256sum src/uart_tx.v src/project.v fpga/tang_mega_138k/uart_demo.v \
    fpga/tang_mega_138k/uart_demo.cst "$out/uart_demo_c.fs" > "$out/SHA256SUMS"
printf 'Built %s/uart_demo_c.fs (revision C only; hardware validation still required).\n' "$out"
