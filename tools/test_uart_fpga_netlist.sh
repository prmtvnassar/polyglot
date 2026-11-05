#!/usr/bin/env bash
# Functional simulation of the actual Gowin-mapped demo (no route delays).
set -euo pipefail
cd "$(dirname "$0")/.."
out=fpga/tang_mega_138k/build/oss-c
iverilog -g2012 -s uart_demo_tb -o "$out/netlist_test.out" \
    "$(yosys-config --datdir)/gowin/cells_sim.v" "$out/synth.v" test/uart_demo_tb.sv
vvp "$out/netlist_test.out"
