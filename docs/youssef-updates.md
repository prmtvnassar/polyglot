# Youssef's updates

A running log of what I did, added and changed. Newest first.

## 2026-12-08

- **`CLAUDE.md` cut down:** done plan steps, the old reference-page table and repeated logging rules are gone, and a short table says where each kind of note goes (live notes for status and messages; the repo logs for what lasts). Why: it repeated itself and the live notes.
- **Started my live notes** (`youssef.md` in the Dropbox folder shared with Rohan), with the fit check: `spi_to_uart` runs on the chip Verilog, but not on either FPGA build (`miso` is on engine pin 2, which neither brings out).
- **Chip test for Rohan's translator** (`test_spi_to_uart` in `test/cocotb_test.py`): a model SPI device sends 7 bytes and the same bytes must come out as UART on pin 4, with exactly 269 x div clocks between start bits (div 1 and 26) and the host bytes never used. Chip pins only. Why: later changes cannot break the translator unnoticed. No change in `src/`. Checked: chip test 5/5, fails with the wrong `mov` word (`0xE301` sends `9E`), 5/5 at gate level on CI's netlist for `7d20bc3`, `bash test/run.sh` passes.
- **`docs/isa.md`:** `mov osr, isr` is `0xE330`; the `0xE303` written there is `mov isr, osr`. The pull request #3 description still has the old value.
- **Local gate-level netlist is not to be trusted:** the one `~/harden/ci.sh` built on 6 December fails every test (unknown values), old tests included, while CI's netlist from the same `src/` passes. `ci.sh` is pinned to an older flow and cell library than CI now uses (cause not confirmed).
- **`firmware/v1/spi_to_uart.asm`** (16 slots, `.div 37`): exchanges a byte as SPI controller, then sends the byte that came back on UART at 115,830 baud. No host: the byte sent counts down 0, 255, 254 ..., so with MOSI wired to MISO the UART shows that sequence. Why: the first translation program (R-31 had not landed), and one that runs on a board with nothing else attached. With side-set on, delays stop at 15, so UART uses 14 ticks per bit; MOSI gets 3 ticks to settle before `in` (2 were one bit late through a jumper in the simulator).
- **`fpga/cmod_a7/`: the engine on the Cmod A7-35T** with the openXC7 flow from the FPGA-Testing repo (`make program` in its toolchain shell). 12 MHz x 60 / 12 = 60 MHz from the clock block, so every `.div` stays the chip's; the program is built into the image (`ASM=` picks another). Engine pin 0 is the board's USB serial, pins 4-7 are Pmod JA 1-4. Built: 399 LUTs, 112 flip-flops, 179 MHz worst case. Not on the board yet (it was not plugged in).
- **`test/testbenches/tb_cmod_a7.v`** (`make sim` in `fpga/cmod_a7`): the same board top in Icarus with the jumper wire; 8 UART bytes 0, 255 ... 249 come out right, and it fails without the wire.

## 2026-12-06

- **Pull request #3** (`youssef/y-21-mov` into `pivoted-main`): asks Rohan to overwrite `pivoted-main` with the `mov` work and the chip build. Next steps named there: more cores for more complex protocols, and verification.
- **`mov dst, src` added (Y-21), in `src/polyglot_core.v` and `tools/engine.js`.** `ctl` sub-operation 3; operand bits 6-4 the source, bits 1-0 the destination. Registers: 0 `osr`, 1 `x`, 2 `y`, 3 `isr`, 4 `pins` (all 8 inputs, source only). Why: every register was an island; now a byte read on one protocol can be sent on another (`mov osr, isr`), a counter can go to the host (`mov isr, x`, `push`), a host byte can set a loop count, and all pins can be read in one tick.
  - Into `osr` it sets 8 bits to send, the same as `pull` and `mov osr, n`, so `out ..., rep` sends the whole byte. Into `isr` it leaves the bit count alone.
  - Written as its own `case` branch: +112 yosys cells (2,925 to 3,037). Sharing the write paths of `mov osr|x|y, n` measured 47 cells worse; a `case` source picker 16 worse. `isr` as a destination cost nothing measurable; `pins` as a source cost 16.
  - Same encoding chosen for source and destination, so a word reads in hex: `mov x, isr` is `0xE331` (3 into 1).
  - Tests: the random programs now include `mov` (about 4,000 `mov` words in 2,000 programs, all matching tick by tick); 6 new broken copies (51 of 51 caught); a direct check that a host byte goes x to osr to isr and back to the host. `docs/isa.md`, `context/context.md` and the engine listing in `sim.html` updated.
  - The simulator part is R-30's work, done here so the Verilog could be tested; Rohan to review.
- **Chip build of the cut plus `mov` (Y-22):** 144,978 µm² (was 156,706 before the cut), +2.98 ns to spare at 60 MHz (was +2.00), 0 layout-rule, LVS and antenna errors. Recorded in `docs/area.md`. The local precheck and gate-level test did not finish (stopped for low memory); GitHub CI runs them on push.

## 2026-12-05

- **Branch `youssef/y-21-mov`** (from `pivoted-main`, `ae660ef`, local only). Why: one place for my tasks due Dec 6: Y-21 (`mov dest, src` in the Verilog), Y-20 (review the cut), Y-09 (board clock and serial out). An uncommitted `.gitignore` line (`/ref-only-learning/`) is not mine to commit with them.
- **CLAUDE.md: change protocol added.** Every change goes into this log in the same session, written by the assistant without being asked. Why: the log had gone five days without an entry, and the competition write-up needs the decisions and their reasons.
- **Windows PATH fixed** (system setting, not in the repo): `C:\Program Files\KeePassXC"` had a stray quote that hid `nodejs` from `cmd`, so `npx` failed. Removed the quote in the Machine PATH. Why: needed to install the tutor skill.
- **Installed the `socratic-tutor` skill** (Jane Street's, from `cardene777/agent-shuriken`) into `~/.claude/skills`. Why: my tasks are taught and quizzed with it, so I understand the Verilog before I change it.
- **Assessments read, nothing changed:** the `pivoted-main` review (tests, chip checks, the six suspected bugs) and the wirelingo repo, a public entry that already has a timing-typed compiler and Lean proofs. The claim in `TASKS.md` that no entry has a compiler is no longer true; Rohan to correct.

## 2026-11-28

- **v1 register cleanup: 8 fewer flip-flops (1,198 to 1,190), same programs.** Decisions and why:
  - **`hunt` became `mode` 3** ("NRZI, still skipping SYNC"; it drops to 1 when SYNC ends). Why: `mode` had an unused value, and NRZI is now just `mode[0]`, which reads more simply.
  - **`prev` went from 8 bits to 1**: the level the last `in` saw on its pin, updated on every tick an `in` is tried. Why: only the `in`'s own pin was ever compared. Not "the named pin every tick": in the USB loop a `jmp` runs between samples, and its "pin" field is part of its address. Difference: after another instruction, an `in` now compares with the last `in` tick, so it also sees an edge that came during that instruction. USB receive still passes against the device model.
  - **Not done**, though possible: Manchester's pin in the side-set registers (−4) and dropping `crem` (−6). Why: they save 10 flip-flops but make the code harder to read and add traps (a program using both features would silently break).
- **Verilog tidy-up (`13ff581`).** The CRC update was written three times and the `out` pin pair four times; each is now written once. Every file got step-by-step comments (a reading guide, the 7 steps of a tick, each register and instruction). Why: the file was unreadable; the duplicates were the only real cuts an over-engineering audit found. yosys formal equivalence proved the logic unchanged against the last commit.
- **Chip build of `13ff581`: timing margin 1.74 to 3.38 ns (about 67 to 75 MHz)**, 163,463 µm², 0 layout errors. Why it matters: merging duplicated logic shortened the slowest paths, which yosys cell counts (−215) could not show. Lesson: judge every Verilog change by the chip build. Precheck and gate-level test did not run (laptop ran out of memory).
- **Layout pictures**: `tools/render_gds.py` draws a build's GDS in the IHP layer colours; v1 in `docs/images/chip-v1-13ff581*.png`. Why: the GDS itself is generated and never committed.
- Yosys on the chip top and the FPGA top, and Verilator `-Wall`: no errors. The one warning (`project.v` is not named after its module) is required by Tiny Tapeout.
- Learning files checked against the code: the divider snippet, the yosys command, a flip-flop split and leftover 50 MHz numbers were wrong; fixed.

## 2026-11-27

- Committed and pushed instruction set v1 (`fc80510`) after the engine tests passed on both engines.
- Branch cleanup. Deleted the local-only branches `REF-01-uart-tx`, `stage-1-revamp`, `week1_tasks_rohan`, `youssef-engine-pinsync` (backup: `D:\protocol-emulator-old-branches.bundle`) and `master` on GitHub (no commits of its own; backup `D:\protocol-emulator-master.bundle`). Why: stale copies confused which branch is current. GitHub now has `main`, `thxgiving-break-rohan-01`, `youssef/y-09-fpga`, `youssef/isa-v1-usb-ethernet`.
- Learning files updated for v1 without new files: `engine-explained.md` (Part 8 on v1, Part 9 on every program and the Verilog it depends on, diagrams redrawn in plain ASCII), v1 notes in `choices.html`, current branches in `github-teamwork.md`.
- Ethernet receive stays a proposal (`docs/ethernet-receive.md`). It needs D-06 (do we want it), D-02 sized for 1.25 MB/s, a Manchester decoder before the December 13 freeze, and a comparator on the board. D-02 and D-06 are decided with Rohan.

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
- Beginner-level comments in `src/polyglot_core.v` (Verilog basics, every signal and instruction); code unchanged.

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

- Y-01 to Y-03: engine in `src/polyglot_core.v` and `src/polyglot_core_imem.v`, pin cleaning in `src/pin_sync.v` with its test, twist shortlist. All tests pass on both engines.
- `ref-only-learning/engine-explained.md` (the engine from first principles, how to design an instruction set) and `github-teamwork.md` (team rules).
