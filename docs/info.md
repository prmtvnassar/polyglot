<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

A reprogrammable serial-protocol engine for the Jane Street protocol emulator ASIC competition. The finished chip is a small
core that runs one program from an on-chip instruction memory. Instructions carry their own delay and an optional "side-set"
pin change, so a program shapes UART, SPI and I2C waveforms cycle by cycle. A timestamped capture block lets the same program
run as a protocol endpoint or as a passive analyser of a live bus. Pins that need open-drain behaviour (I2C) use the per-pin
output enables of the bidirectional pins.

**Current state (early build):** `src/project.v` is still the Tiny Tapeout template (`uo_out = ui_in + uio_in`). The first real
design is a fixed-divisor UART transmitter: while `ui[0]` is high it sends `0x55` repeatedly on `uo[0]` at 8N1 (task INF-07).
The reprogrammable core is built on top of that.

## How to test

Once the UART transmitter lands: reset the chip (`rst_n` low for a few clock cycles, then high), drive `ui[0]` high, and read
`uo[0]` with a UART receiver set to 8N1. You should see `0x55` repeatedly.

In simulation: `cd test && make -B` (cocotb). Gate-level: `make -B GATES=yes` after a GDS run.

## External hardware

None for the UART demo: connect `uo[0]` to the RX pin of a 3.3 V USB-serial adapter. I2C will need pull-up resistors on a Pmod
(3.3 V); this section is updated when the protocol engine lands.
