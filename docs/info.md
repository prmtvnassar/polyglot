## How it works

A reprogrammable serial-protocol engine for the Jane Street protocol emulator ASIC competition. One small engine runs a short program from on-chip memory. The program switches pins on and off and reads them with exact timing, so loading a different program makes the same hardware speak UART, SPI or I2C. Open-drain lines (I2C) use the per-pin output enables of the bidirectional pins. The instruction set is in `docs/isa.md`.

**Current state:** `src/project.v` is still the Tiny Tapeout template (`uo_out = ui_in + uio_in`). The engine is tested in simulation and is not on the chip pins yet.

## How to test

In simulation: `bash test/engine/run.sh` for the engine, `cd test && make -B` for the chip top.

## External hardware

None yet. I2C will need pull-up resistors on a 3.3 V Pmod.
