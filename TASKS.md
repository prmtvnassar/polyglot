# Tasks

**Goal:** a chip that runs UART, SPI and I2C from loadable programs, plus one twist of our own. Deadline January 18, 2027. Our target January 11.

**Who owns what**

| | Owns |
| --- | --- |
| Rohan (R) | The programs (`firmware/`), the assembler and the simulator |
| Youssef (Y) | The Verilog (`src/`), the chip build, the board |
| Both | The instruction set, the twist, the host link |

**What is ours.** The trial engine is the tested starting point: reference Verilog in `test/engine/reference/te16_core.v`, assembler and simulator in `tools/engine.js`, five programs in `firmware/`. What we submit is our own programs, our own Verilog and our own twist, built on top.

**Rules**

- The instruction set only changes when a test shows a need. Write the finding down first.
- Run `bash test/engine/run.sh` before every push.
- Record every limit you measure in `docs/results.md`: what was tested, the number, pass or fail.
- Tick a box only when the test passes.

## Done

- [x] Template builds as a chip; lint and tests run in CI
- [x] Instruction set written down (`docs/isa.md`)
- [x] Five reference programs pass every byte value: UART send, UART receive, SPI, I2C write, I2C read
- [x] Reference Verilog matches the simulator on 5,000 random programs
- [x] Tests catch 32 deliberately broken copies of the Verilog
- [x] Tests can run on our own files (`FIRMWARE=`, `ENGINE_V=`, `ENGINE_JS=`)

## Before Friday (Nov 16 to 20)

| ID | Task | Who | Done |
| --- | --- | --- | --- |
| R-01 | Install the tools; all tests pass on your machine | R | [ ] |
| R-02 | Run the five programs in `sim.html` until the timing makes sense | R | [ ] |
| R-03 | Make UART send and UART receive your own in `firmware/`; `bash test/engine/run.sh` passes for both | R | [ ] |
| R-04 | Bring a shortlist of two twists (`docs/isa.md` section 10) | R | [ ] |
| Y-01 | Write your own engine in `src/`, memory in its own file; `ENGINE_V=...` passes | Y | [x] |
| Y-02 | Pin cleaning: two flip-flops on each input pin | Y | [x] |
| Y-03 | Bring a shortlist of two twists | Y | [x] |
| B-01 | Create `docs/results.md` | Both | [x] |

## Friday meeting (Nov 20): decide

| ID | Decision | Done |
| --- | --- | --- |
| D-01 | The twist, and what we leave out | [ ] |
| D-02 | The host link: how programs and bytes get in and out, and which pins | [ ] |
| D-03 | One engine or two (two lets UART send and receive at once) | [ ] |
| D-04 | Memory size: 64 instructions today, I2C read uses 51 | [ ] |
| D-05 | Assembler and simulator: stay in JavaScript or move to Python | [ ] |
| D-06 | Two extra protocols to try (candidates: 1-Wire, LED strip) | [ ] |
| D-07 | What we drop first if time runs short | [ ] |
| D-08 | How we check in over the break | [ ] |

## Over the break, apart (Nov 21 to 29)

Rohan is home with no board: simulation only. Youssef has the board.

| ID   | Task                                                                                                                               | Who | Done |
| ---- | ---------------------------------------------------------------------------------------------------------------------------------- | --- | ---- |
| R-05 | Own SPI, I2C write and I2C read; `bash test/engine/run.sh` passes for all five                                                     | R   | [ ]  |
| R-06 | UART stress: speeds from 9,600 up to the fastest that works; sender clock off by up to 8%; short glitches; host byte arriving late | R   | [ ]  |
| R-07 | SPI stress: all four clock modes; both bit orders; fastest clock; several bytes in one transfer; 16-bit words                      | R   | [ ]  |
| R-08 | I2C stress: timing rules at 100 kHz and 400 kHz; clock held low for a long time; clock stuck low forever (expect a hang)           | R   | [ ]  |
| R-09 | Try UART send and receive at once on one engine; write down what breaks                                                            | R   | [ ]  |
| R-10 | Try the two extra protocols; write down what works and what the instruction set is missing                                         | R   | [ ]  |
| Y-04 | Engine on the chip pins in `src/project.v`, with a temporary loader; lint and tests pass                                           | Y   | [x]  |
| Y-05 | First chip build; record size and timing in `docs/area.md`                                                                         | Y   | [x]  |
| Y-06 | Chip build with 32 and 64 instructions, to see what memory costs                                                                   | Y   | [ ]  |
| Y-07 | Byte queues between host and engine                                                                                                | Y   | [ ]  |
| Y-08 | Host link in Verilog, as decided in D-02                                                                                           | Y   | [ ]  |
| Y-09 | Board prep: board files in the repo; one program built into the image; pins measured                                               | Y   | [ ]  |
| Y-10 | Tests for load one program, run, load another, run; reset in the middle of a transfer                                              | Y   | [ ]  |

## After the break (Nov 30 to Dec 13)

| ID | Task | Who | Done |
| --- | --- | --- | --- |
| B-02 | Go through the findings together; accept or reject each change | Both | [ ] |
| R-11 | Add the twist to the assembler and the simulator; write a program that uses it | R | [ ] |
| Y-11 | Add the twist to the Verilog | Y | [ ] |
| B-03 | All tests pass with all three settings on our own files | Both | [ ] |
| B-04 | Board: programs loaded through the host link; UART, SPI and I2C against real devices | Both | [ ] |
| B-05 | **Dec 13: freeze the instruction set.** Update `docs/isa.md` | Both | [ ] |

## To submission (Dec 14 to Jan 11)

| ID | Task | Who | Done |
| --- | --- | --- | --- |
| Y-12 | Chip build every week; fix size, routing and timing problems | Y | [ ] |
| Y-13 | Pass the Tiny Tapeout fabrication checks | Y | [ ] |
| Y-14 | Tests pass on the built chip netlist | Y | [ ] |
| R-12 | Loader script for the host: reset, load, run, read back | R | [ ] |
| R-13 | Document each program and its expected waveform | R | [ ] |
| B-06 | Prove the key safety rules (for example: an I2C pin never drives high) | Both | [ ] |
| B-07 | Short demo of the three protocols and the twist | Both | [ ] |
| B-08 | Write-ups: how it works, how it was tested, measured limits, how AI was used | Both | [ ] |
| B-09 | Update `info.yaml` pin names and `docs/info.md` | Both | [ ] |
| B-10 | Make the repo public; build from a clean copy; all checks pass | Both | [ ] |
| B-11 | **Jan 11: submit** and save the confirmation | Both | [ ] |
