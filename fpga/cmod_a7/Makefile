# Cmod A7-35T build with openXC7 (no Vivado). From the FPGA-Testing repo's toolchain shell:
#   make program                                  build and load spi_to_uart.asm
#   make program ASM=../../firmware/v1/uart_tx.asm  any other program
PROJECT   = cmod_top
FAMILY    = artix7
PART      = xc7a35tcpg236-1
XDC       = cmod-a7-35t.xdc
JTAG_LINK = --board cmoda7_35t
ADDITIONAL_SOURCES = ../../src/polyglot_core.v ../../src/pin_sync.v
PNR_ARGS  = --freq 60
ASM      ?= ../../firmware/v1/spi_to_uart.asm
FPGA_TESTING ?= ../../../FPGA-Testing
CHIPDB    = $(FPGA_TESTING)/chipdb

include $(FPGA_TESTING)/openXC7.mk

# the program is part of the image: rebuild when the .asm or the assembler changes
.PHONY: FORCE
program.vh: FORCE
	node program_vh.js $(ASM) > $@.tmp && (cmp -s $@.tmp $@ || mv $@.tmp $@); rm -f $@.tmp
${PROJECT}.json: program.vh

clean: clean-program
.PHONY: clean-program
clean-program:
	rm -f program.vh

# the same top in the Verilog simulator, with a MOSI-MISO wire: no board or toolchain shell needed
.PHONY: sim
sim: program.vh
	iverilog -g2012 -DSIM -I. -o sim.vvp cmod_top.v ../../src/polyglot_core.v ../../src/pin_sync.v ../../test/testbenches/tb_cmod_a7.v && vvp -n sim.vvp; rm -f sim.vvp
