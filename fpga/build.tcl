# FPGA test of the whole chip on the Tang Mega 138K core + NEO dock (task Y-09). See board_top.v.
#   cd fpga && gw_sh build.tcl
#   programmer_cli --device GW5AST-138C --operation_index 2 --fsFile impl/pnr/polyglot_core.fs   (SRAM: gone at power off)
# Reports: impl/pnr/polyglot_core.rpt.txt (size), impl/pnr/polyglot_core.tr (timing). impl/ is git-ignored.
# Part and device version from Sipeed's own 138K examples.
set_device -name GW5AST-138C GW5AST-LV138PG484AC1/I0
add_file ../src/project.v
add_file ../src/polyglot_core.v
add_file ../src/pin_sync.v
add_file board_top.v
add_file board.cst
add_file timing.sdc
set_option -top_module board_top
set_option -verilog_std v2001
set_option -output_base_name polyglot_core
set_option -use_done_as_gpio 1      ;# G11 and U12 are the core board's DONE and READY LEDs
set_option -use_ready_as_gpio 1
run all
