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

**Current implementation:** a reusable 8N1 UART transmitter, integrated as a reference before the programmable core.
At a 50 MHz clock, divisor 434 gives approximately 115200 baud. `ui[7:0]` supplies the byte;
`uio[0]` requests transmission when `uo[1]` (busy) is low. `uo[0]` is TX. All bidirectional pins remain inputs.
The byte is latched on acceptance. Requests during busy are ignored; holding SEND high repeats bytes with one idle clock
between frames. Reset aborts transmission on the next clock edge, drives TX high and clears busy. `ena` gates new requests;
accepted frames finish even if `ena` goes low. The engine and capture blocks described above remain planned work.

## How to test

Reset the chip (`rst_n` low for a few clock cycles, then high), supply `0x55` on `ui[7:0]`, and drive `uio[0]` high.
Read `uo[0]` with a UART receiver set to 115200, 8N1, no flow control. You should see `U` repeatedly.
Data and SEND must meet setup/hold timing to `clk`; they are not asynchronous host inputs.
The [Tang Mega 138K Dock guide](../fpga/tang_mega_138k/README.md) provides the board wrapper, projects and test instructions.

In simulation: `cd test && make -B` (cocotb). Gate-level: `make -B GATES=yes` after a GDS run.

## External hardware

For an external adapter, connect TX to a compatible receiver's RX and share ground. The Tang Mega 138K Dock wrapper uses
the onboard USB-JTAG/UART bridge, so no separate serial adapter is needed for that demo. External Dock GPIO is 3.3 V;
use the eventual ASIC carrier's documented voltage requirements for ASIC hardware.
