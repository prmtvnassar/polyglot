# Rohan's updates

A running log of what I did, added and changed. Newest first.

## 2026-12-08

- **`firmware/` is translators only.** `spi_to_uart.asm` moved up from `firmware/v1/`. Removed the ten single-protocol programs (UART, SPI, I2C, v0 and v1), their tests, their `sim.html` v1 tabs and their copies in `tools/engine.js`. Why: what makes this chip ours is one protocol in, another out, with no host in between. Commit `26792ed` has what was removed.
- **`mov` now uses Youssef's encoding** (pull request #3), in `tools/engine.js`, `test/programs.test.js` and `docs/isa.md`. We had each built it with different bits, so `spi_to_uart` sent wrong bytes on Youssef's engine. `mov` can now also read all 8 pins (`pins`). Checked: `spi_to_uart` matches Youssef's Verilog on every tick.
- The Verilog test now tries 200 random programs per broken copy (was 50): with the standalone programs gone, 50 missed one of the 45 bugs. All 45 are caught again.

## 2026-11-28

- **Pivot:** the twist is a protocol compiler (describe a protocol, get a program or a clear reason why none exists), plus `mov` between registers so the chip can read one protocol and send another. Plan, decisions and dates in `TASKS.md`.
- **Cut USB and Ethernet** from the engine, the simulator and the tests: the checksum unit, line coder, bit clock, `eop`, `wait change`, `pull nowait`, and `usb.asm`, `eth_tx.asm`. Only those two programs used them. Engine 4,274 to 3,654 yosys cells, 162 to 99 flip-flops besides memory. Why and every number: `docs/results.md`, top section. Commit `a366702` has what was cut.
- **Renamed** the engine from TE-16 / `te16_core` to `polyglot_core`, everywhere.
- **Tests restructured:** `bash test/run.sh` runs `programs.test.js` (every program), `verilog.test.js` (Verilog against the simulator, then 45 broken copies), control, pin cleaning and lint, in 30 seconds. The reference engine is retired; its broken copies now test our engine.
- Found: switching programs needs a chip reset (stopping keeps `pc` and the pins), and the UART stop-bit trim fails the 143-tick check. Both in `context/context.md` and `TASKS.md`.

## 2026-11-22

- Restructured the repo for good (map and rules in `README.md`, "Where things are"):
  - Deleted `isa-trial-0/` again: Youssef's commit `7b4e6eb` had re-added 46 generated trace files from old scripts. `.gitignore` now blocks generated output (`*.vvp`, `run/`, `isa-trial-0/`).
  - `learning/`: `sim.html`, `core.html`, `choices.html`. `sim.html` now loads `tools/engine.js` directly, so `build.js` and `sim.src.html` are gone.
  - `tools/`: `engine.js` (assembler and simulator) and `lint.sh`.
  - `test/engine/`: `run.sh` and the JavaScript tests, plus `reference/polyglot_core.v`. `test/testbenches/`: `tb_control.v`, `tb_lockstep.v`, `tb_pinsync.v`. cocotb (`Makefile`, `test.py`, `tb.v`) stays at the top of `test/` for Tiny Tapeout.
  - Deleted the unused template picture `docs/images/template-6x4-gds.png`.
  - Renamed `learning/` to `ref-only-learning/`: reference pages only, not where our work goes.
  - Renamed `test/test.py` to `test/cocotb_test.py` (the Makefile names it). The cocotb chip test passes: 1 of 1.
  - Full engine tests pass on the reference and on Youssef's engine. `sim.html` checked in headless Chrome.

## 2026-11-20

- Merged Youssef's `stage-1-revamp` work (up to `5ad2726`: his engine in `src/`, pin cleaning and its test, faster `lockstep.js`, `.gitattributes`) into `week1_tasks_rohan`. Resolved 4 conflicts; his notes moved into `context/context.md`. Program tests pass; Verilog steps not run yet (no `iverilog` here).
- Renamed `tools/lab/` to `tools/soft_sim/` and `lab.html` to `sim.html`. Moved `engine.js` and the test scripts (`common.js`, `lockstep.js`, `programs.test.js`) in there too, so all the JavaScript and HTML is in one place. `bash test/engine/run.sh` still runs everything.
- Moved the reference Verilog (`polyglot_core.v`) and the browser pages (`lab/`) out of `test/` into `tools/`, so `test/` holds only tests.
- Removed `isa-trial-0/`: reference Verilog moved to `test/engine/polyglot_core.v`; `lab.html`, `core.html`, `choices.html` and the lab build files moved to `test/lab/`. Tests and the lab build updated; program tests pass.
- Removed `firmware/reference/`: the five programs now live in `firmware/` and I edit them in place. Tests default to `firmware/`, and every doc that pointed at the old folder now points at the new one.
- Moved `engine.js` out of `isa-trial-0/lab/` into `tools/engine.js`. It is now the only copy: tests and `lab.html` both use it, and I edit it directly.
- Went through UART send and receive in `lab.html`; timing makes sense (R-02, UART part).
- Found a small speedup for UART send: back-to-back bytes take 143 ticks instead of 140. Shortening the stop bit to `[10]` fixes it. Goes into my own `firmware/uart_tx.asm` (R-03).
- Repo cleanup: merged `docs/submission.md` into `Roadmap.md`; merged `context/decisions.md` and `context/notes.md` into `context/context.md`; deleted `docs/SETUP.md` and `isa-trial-0/.gitignore`.
- Trimmed `isa-trial-0/`: deleted old test scripts and the broken Verilog copy in `lab/`, and the `core.html` build scripts. Moved `viz/core.html` up to `isa-trial-0/core.html`.

## 2026-12-05
 - Established initial test benchmark as `uart-to-spi.asm`
 - Need to implement `mov` because ISR can't move to OSR without it
 - Established this tool as a non-HITL processor, which is precisely what makes it unique; it uses a relatively higher deterministic program counter which is what gives us such powerful control
 - Going to try to implement this asm in the html visualizer
 - chip_rx -> isr -> mov osr, isr -> osr -> chip_tx
 - made `socratic-state.txt` (gitignored) to keep my assymetric timing learning in check 
 - R-30, R-31, R-32 done: `mov dest, src` in `tools/engine.js`, `firmware/v1/spi_to_uart.asm` (SPI in, UART out, no host), and an SPI → UART tab in `sim.html` with a Play button. All 256 byte values pass; the Verilog side waits on Y-21

## 2026-12-07
 - Created shared context Dropbox system
 - Discussed `mov` v. raw `out`; *settled that `mov` is integral*
 - Where does `wait 0, drdy` go?