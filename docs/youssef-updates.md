# Youssef's updates

A running log of what I did, added and changed. Newest first.

## 2026-11-26

- Instruction set v1 on `youssef/isa-v1-usb-ethernet` (`docs/isa.md` section 11), with the Verilog. Decisions and why:
  - **The host does no protocol work.** It sends payload and counts. A CRC unit (USB CRC-5/16, Ethernet CRC-32), a line coder (NRZI with bit stuffing, Manchester), a bit clock and `eop` do the rest. Why: the engine has no arithmetic, and a CRC in software would need hundreds of instructions per byte.
  - **Small shared blocks, not one block per protocol.** The CRC unit and line coder serve USB, Ethernet and any future protocol with a CRC or line code. Why: flexibility is the main judging criterion.
  - **A bit clock (`code ..., P`)** makes `in`/`out` wait for the next bit, and a waiting `in` re-centres on edges. Why: loop overhead stops mattering, so programs get short, and USB stays in step with a device 1.5% off.
  - **`rep`**: one `in`/`out` moves a whole byte. Why: memory is 64 slots; USB needs 57, Ethernet 46.
  - **Everything lives in bits v0 left at 0, plus instruction 7.** Why: Rohan's five programs and the reference stay valid.
  - **Written as one block of plain logic, in the model's order.** Why: so `lockstep.js` can compare every register every tick.
- Programs (`firmware/v1/`): UART 3 Mbaud (6 and 5 instructions), SPI 15 MHz, I2C 1 MHz (write 28 to 19, read 51 to 39), USB low speed host with keep-alive, Ethernet 10BASE-T send with link pulses.
- Tests: `v1.test.js` (5,234 checks), lockstep on our Verilog with 2,000 random v1 programs, `v1_broken.js` (31 of 31 broken copies caught), chip test with Ethernet (Python's own CRC-32) and SPI at 15 MHz through the pins.
- Bugs the tests caught: a USB ACK sent while the device was still ending its packet; CRC bytes fed back into the CRC unit; a START before the host's first byte; the Ethernet length byte taken too late for a one-byte host link.
- Research: `docs/ethernet-receive.md` (needs a comparator, a hardware decoder and a faster host link), `docs/protocol-tricks.md` (WS2812, SPI daisy chain, 1-Wire next). Protocol facts checked against sources: `docs/usb-ethernet-facts.md`.
- `tools/watch.js`: live monitor per protocol. `sim.html` has a tab for each v1 program, and now declares UTF-8.
- Every branch is 8x4 from now on. Merged `youssef/tt-8x4` into `youssef/y-09-fpga`, which now carries every choice: optimized core, 60 MHz, 8x4, `@ttihp27a`.
- First 8x4 / 60 MHz chip build, run locally: 11.6% used, about 88 MHz worst case, precheck and gate-level test pass (`docs/area.md`).
- Chip build of instruction set v1: 13.7% used, about 67 MHz worst case (60 MHz met with 1.74 ns to spare), precheck passes, gate-level test 4 of 4. Why it is worth it: 18% more area buys USB and Ethernet with no work on the host. The cost to watch is timing, not area.

## 2026-11-25

- Chip clock 50 to 60 MHz: `info.yaml`, `src/config.json` (16.666 ns), `tools/engine.js`, `firmware/` dividers (UART 37, I2C 60, SPI 2), chip test, docs, `sim.html`. FPGA stays at 50 MHz (board crystal). Engine tests, lint and the chip test pass at 60 MHz.
- Local copy of the GitHub checks in WSL (`~/harden/ci.sh`, outside the repo): chip build, precheck, gate-level test, docs, FPGA. Needed because GitHub Actions minutes ran out.
- Beginner-level comments in `src/te16_core.v` (Verilog basics, every signal and instruction); code unchanged.

## 2026-11-24

- Y-05: size and timing of the GitHub chip builds in `docs/area.md`. 11.6% of 8x4 used; about 87 MHz worst case before the optimizer, 79 MHz after; every physical check passes. 60 MHz has about 4 ns to spare.
- `docs/results.md` opens with what the optimized core changed and why.
- `.gitignore`: Neovim setup files (`.nvim.lua`, `.exrc`, swap files and others).
- Pinged Rohan on GitHub: builds done, local tools being installed, D-02 next.

## 2026-11-22

- Optimized core (`1c25e4c`, `90fcfe1`, `cd3dfe1`): 2,979 to 2,893 cells, 1,213 to 1,194 flip-flops, 289 to 275 lines, same behaviour. Decision log in `docs/results.md`.
- Y-09 (`youssef/y-09-fpga`): the board is a Tang Mega 138K core on the NEO dock. `fpga/board_top.v` plays host and loads UART send through the chip's loader; pins from Sipeed's pin file. Loads and simulates; the serial link to the laptop sends 0 bytes (F-5 blocked).
- `youssef/tt-8x4`: chip size 8x4 tiles, Tiny Tapeout actions `@ttihp27a`. Chip build passes.
- Y-04 (`youssef/y-04-chip-pins`): engine on the chip pins in `src/project.v`, pin cleaning on every input, temporary SPI loader, status on `uo[3:1]`.
- `test/cocotb_test.py` (was `test.py`): UART send and receive through the chip pins; also runs on the gate-level netlist. Caught two planted loader bugs.
- CI job `engine`: engine tests on `src/` and on the reference on every push.
- Merged Rohan's restructure (`thxgiving-break-rohan-01`); learning notes in `ref-only-learning/`.

## 2026-11-20

- Y-01 to Y-03: engine in `src/te16_core.v` and `src/te16_imem.v`, pin cleaning in `src/pin_sync.v` with its test, twist shortlist. All tests pass on both engines.
- `ref-only-learning/engine-explained.md` (the engine from first principles, how to design an instruction set) and `github-teamwork.md` (team rules).
