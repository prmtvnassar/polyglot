<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

A reprogrammable serial-protocol engine for the Jane Street protocol emulator ASIC competition. A small engine runs one
program from a 64-instruction memory and drives 8 pins with exact timing. The same chip speaks UART, SPI or I2C depending
on the program loaded. Each instruction carries its own delay; `wait` stalls on a pin level, and pins can be driven,
released (open drain for I2C) and read back. The instruction set is in `docs/isa.md`.

The engine advances one instruction per tick; the host sets a divider, so a tick is every `div` clocks (60 MHz clock).

The engine's 8 pins are `uio[7:0]`. A host loads programs and moves bytes through a **temporary** loader: SPI mode 0, the
host is the controller, at most 6 MHz.

| Pin | Use |
| --- | --- |
| `ui[0]`, `ui[1]`, `ui[2]` | Host SCK, COPI, CS_N |
| `uo[0]` | Host CIPO: the received byte, msb first |
| `uo[1]` | TX_FULL: the host's byte has not been taken yet |
| `uo[2]` | RX_FULL: a received byte is waiting |
| `uo[3]` | RUN |

Each transfer starts with a command byte:

| Command | Then | Does |
| --- | --- | --- |
| `01` | `hi lo` pairs | Load program words into slots 0, 1, 2, ... (stop the engine first) |
| `02` | `hi lo` | Set the divider |
| `03` | `b` | Run when bit 0 is 1, stop when 0 |
| `04` | `b` | A byte for the program to `pull` |
| `05` | any byte | Read the received byte on CIPO; clears RX_FULL |

## How to test

1. Reset the chip.
2. Send `03 00` (stop), `01` with all 64 program words, `02 00 25` (divider 37), `03 01` (run).
3. With the UART send program (`UART_TX` in `test/cocotb_test.py`), send `04 41`: engine pin 0 (`uio[0]`) sends `A` at 115200 baud, 8N1.
4. With the UART receive program (`UART_RX`, same file), send a byte into `uio[0]`, wait for RX_FULL, then send `05 00` and read it on CIPO.

In simulation: `cd test && make -B` (cocotb, both tests above). Gate-level: `make -B GATES=yes` after a chip build.

## External hardware

Pull-up resistors on the I2C lines (SCL, SDA). A host that can drive SPI, such as the demo board's microcontroller.
