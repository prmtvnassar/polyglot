# Build the chip design for the Tang Mega 138K FPGA (task Y-09). Size and timing only:
# no pin file yet, so the tool picks the pins. Do NOT load this bitstream onto the board.
#   cd fpga/tang_mega_138k && gw_sh build.tcl
# Reports: impl/pnr/te16.rpt.txt (size), impl/pnr/te16.tr (timing). impl/ is git-ignored.
# Part: Tang Mega 138K (484-pin). The 138K Pro is GW5AST-LV138FPG676AC1/I0; same core.
set_device -name GW5AST-138C GW5AST-LV138PG484AC1/I0
add_file ../../src/project.v
add_file ../../src/te16_core.v
add_file ../../src/te16_imem.v
add_file ../../src/pin_sync.v
add_file timing.sdc
set_option -top_module tt_um_prmtvnassar_protocol_emulator
set_option -verilog_std v2001
set_option -output_base_name te16
run all
