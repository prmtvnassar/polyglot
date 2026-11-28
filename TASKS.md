# Tasks

**Goal:** a chip that runs UART, SPI and I2C (and, with instruction set v1, USB and Ethernet) from loadable programs, plus one twist of our own. Deadline January 18, 2027. Our target January 11.

**Who owns what**

| | Owns |
| --- | --- |
| Rohan (R) | The programs (`firmware/`), the assembler and the simulator |
| Youssef (Y) | The Verilog (`src/`), the chip build, the board |
| Both | The instruction set, the twist, the host link |

**Rules**

- The instruction set only changes when a test shows a need. Write the finding down first.
- Run `bash test/engine/run.sh` before every push.
- Record every limit you measure in `docs/results.md`: what was tested, the number, pass or fail.
- Tick a box only when the test passes.

**Where we are (Nov 28).** Instruction set v1 runs in the simulator, the Verilog (`src/te16_core.v`, branch `rtl-redone`) and the chip build: seven programs in `firmware/v1/`, every test passing, Tiny Tapeout precheck and gate-level test passing, 13% of the 8x4 area used. Nothing has run on real hardware, and the host link is still the temporary loader (one byte each way, about 185 clocks per byte).

## Decide together (overdue: due Nov 20)

| ID | Decision | Done |
| --- | --- | --- |
| D-01 | The twist, and what we leave out | [ ] |
| D-02 | The host link: interface, pins, speed (Ethernet at full rate needs a byte every 48 clocks), queue depth | [ ] |
| D-03 | One engine or two or more (area allows about 5) | [ ] |
| D-04 | Memory size and kind: 64 words in flip-flops today; 128 words, latches or SRAM | [ ] |
| D-05 | Assembler and simulator: stay in JavaScript or move to Python | [ ] |
| D-06 | Adopt instruction set v1 (USB, Ethernet) as ours, or which parts of it | [ ] |
| D-07 | What we drop first if time runs short | [ ] |
| D-08 | Which branch is the shared one (`rtl-redone` carries everything so far) | [ ] |

## Rohan: programs and stress tests

| ID | Task | Done |
| --- | --- | --- |
| R-01 | Install the tools; all tests pass on your machine | [ ] |
| R-02 | Read the v1 programs in `sim.html` and `ref-only-learning/engine-explained.md` Part 11 until the timing makes sense | [ ] |
| R-06 | UART stress: speeds from 9,600 up; sender clock off by up to 8%; short glitches; host byte arriving late | [ ] |
| R-07 | SPI stress: all four clock modes; both bit orders; 16-bit words | [ ] |
| R-08 | I2C stress: clock held low for a long time; clock stuck low (v1 timed `wait` should give up, not hang) | [ ] |
| R-10 | Try two extra protocols (1-Wire, LED strip); write down what the instruction set is missing | [ ] |
| R-12 | Host loader script: reset, load, run, send and read bytes (after D-02) | [ ] |

## Youssef: Verilog, chip, board

| ID | Task | Done |
| --- | --- | --- |
| Y-07 | Byte queues between host and engine | [ ] |
| Y-08 | Host link in Verilog, as decided in D-02; replaces the temporary loader in `src/project.v` | [ ] |
| Y-09 | Board: one program built into the FPGA image; pins measured; fix the silent serial link (COM6) | [ ] |
| Y-10 | Tests: load one program, run, load another, run; reset in the middle of a transfer | [ ] |
| Y-15 | More engines, if D-03 says so; shared memory with two read ports | [ ] |

## Together, to the freeze (Dec 13)

| ID | Task | Who | Done |
| --- | --- | --- | --- |
| R-11 / Y-11 | The twist in the assembler, simulator and Verilog, with a program that uses it | Both | [ ] |
| B-03 | All tests pass with all three settings on our own files | Both | [ ] |
| B-04 | Board: programs loaded through the host link; every protocol against real devices | Both | [ ] |
| B-05 | **Dec 13: freeze the instruction set.** Update `docs/isa.md` | Both | [ ] |

## To submission (Dec 14 to Jan 11)

| ID | Task | Who | Done |
| --- | --- | --- | --- |
| Y-12 | Chip build every week (`~/harden/ci.sh`): size, timing, precheck, gate-level test in `docs/area.md` | Y | [ ] |
| R-13 | Document each program and its expected waveform | R | [ ] |
| B-06 | Prove the key safety rules (for example: an I2C pin never drives high) | Both | [ ] |
| B-07 | Short demo of the protocols and the twist | Both | [ ] |
| B-08 | Write-ups: how it works, how it was tested, measured limits, how AI was used | Both | [ ] |
| B-09 | Update `info.yaml` pin names and `docs/info.md` | Both | [ ] |
| B-10 | Make the repo public; build from a clean copy; all checks pass | Both | [ ] |
| B-11 | **Jan 11: submit** and save the confirmation | Both | [ ] |
