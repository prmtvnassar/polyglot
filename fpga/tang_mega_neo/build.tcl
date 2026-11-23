# Build the chip design for the Tang Mega NEO FPGA (task Y-09). Size and timing only:
# no pin file yet, so the tool picks the pins. Do NOT load this bitstream onto the board.
#   cd fpga/tang_mega_neo && gw_sh build.tcl
# Reports: impl/pnr/te16.rpt.txt (size), impl/pnr/te16.tr (timing). impl/ is git-ignored.
# Part: GW5AT-60, 484-pin package (confirm against the chip ID once the board is on USB).
set_device -name GW5AT-60B GW5AT-LV60PG484AC1/I0
add_file ../../src/project.v
add_file ../../src/te16_core.v
add_file ../../src/te16_imem.v
add_file ../../src/pin_sync.v
add_file timing.sdc
set_option -top_module tt_um_prmtvnassar_protocol_emulator
set_option -verilog_std v2001
set_option -output_base_name te16
run all
