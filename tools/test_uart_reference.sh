#!/usr/bin/env bash
# Exhaustive core tests plus the actual FPGA wrapper (no board required).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p test/sim_build/reference
for divisor in 1 2 3 16 434; do
    out="test/sim_build/reference/uart_${divisor}.out"
    iverilog -g2012 -Wall -s uart_tx_tb -Puart_tx_tb.DIVISOR="$divisor" \
        -o "$out" src/uart_tx.v test/uart_tx_tb.sv
    vvp "$out"
done
# Validate the area-comparison baseline against the same external contract.
iverilog -g2012 -Wall -s uart_tx_tb -DUART_TX_MODULE=uart_tx_counted \
    -o test/sim_build/reference/counted.out test/area/uart_tx_counted.v test/uart_tx_tb.sv
vvp test/sim_build/reference/counted.out
iverilog -g2012 -Wall -s uart_demo_tb -o test/sim_build/reference/board.out \
    src/uart_tx.v src/project.v fpga/tang_mega_138k/uart_demo.v test/uart_demo_tb.sv
vvp test/sim_build/reference/board.out
