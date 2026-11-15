# Generic Yosys synthesis of the core; prints the cell counts quoted on the pages.
# Run from isa-trial-0/viz in WSL (needs oss-cad-suite).
export PATH=$HOME/oss-cad-suite/bin:$PATH
yosys -q -p 'read_verilog ../lab/te16_core.v; synth -flatten -top te16_core; tee -q -o synth_stat.txt stat'
sed -n '/te16_core/,$p' synth_stat.txt
