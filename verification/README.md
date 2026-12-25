# Verification

Two things live here: the **verification loop**, which checks every change to the engine with every method we have, and the **100 protocol programs** it uses as part of its stimulus (second half of this page).

The current result is always in [docs/verification.md](../docs/verification.md).

## The loop

```bash
bash verification/verify.sh quick    # about 1 minute: after every edit
bash verification/verify.sh full     # about 10 minutes: before every push; rewrites docs/verification.md
bash verification/verify.sh deep     # an hour or more: overnight
```

In Claude Code: `/verify quick`, `/verify full`, `/verify deep`. The command starts the verifier agent, which runs the script, explains every failure, and closes holes.

It has a script side and an agent side.

**The script side** runs one stage per method and records a number for each. Anyone can rerun it; GitHub runs `full` on every push.

| Stage | Method | What it shows |
| --- | --- | --- |
| lint | Lint (Verilator) | No width mismatches, latches, or unused or undriven signals |
| suite | Lockstep (`bash test/run.sh`) | The Verilog and the simulator agree on every register after every tick, on the firmware and on random programs; 62 hand-written broken copies are all caught |
| simcheck | Second lockstep, live rules, functional coverage (`simcheck.js`) | The same comparison on different random programs, with every rule below checked on every clock, and a count of which instruction forms were really exercised (121 bins) |
| verilator | A second simulator, line coverage | The result does not depend on one Verilog simulator; every line of the engine was reached |
| formal | Formal proof (SymbiYosys, `formal/`) | The rules hold for **every** program, state and input, not a sample (see below) |
| encodings | Assembler against the document | Examples worked out by hand from `docs/isa.md` assemble to the same words |
| protocols | 100 protocol programs | Each speaks its protocol to an independent device model, at the latest and the earliest pin delay the chip can have, and matches the Verilog tick by tick |
| equiv | Equivalence proof (Yosys, `formal/equiv.ys`) | The gates synthesized from the Verilog do exactly what the Verilog says |
| mutants | Mutation testing (`mutate.js`) | Small automatic edits to the Verilog are caught by the lockstep or by the proofs. A survivor is a hole in the checks, or needs a written reason |
| proofs | The same edits, judged by the formal proofs alone (`mutate.js --proofs-only`) | The proofs can fail, and catch bugs without any simulation. The unmodified engine goes through first as a control and must pass |
| chip | Whole chip through its pins (cocotb) | The engine, pin cleaning and loader together |

Timing, layout rules and the gate-level test of the real chip netlist run in the `gds` workflow on GitHub.

**The rules** (`formal/engine_props.vh`) are written once and used three ways: proven by SymbiYosys, and checked on every clock of every simulation on Icarus and on Verilator.

| Rules | Say |
| --- | --- |
| `t_` exact timing | A tick comes exactly every `div` clocks. An instruction with delay n is followed by exactly n idle ticks. Nothing changes between ticks, on a delay tick, or during a stall |
| `s_` pin safety | Reset lets go of every pin. An open-drain pin is never driven high. Side-set wins on its pin. An instruction moves only the pins it names |
| `c_` instruction correctness | After every clock, every register equals what `docs/isa.md` says, as modelled in `formal/isa_spec.v` |
| `m_` program memory | A slot keeps the last word written to it |
| `r_` reach points | The proof tool must find a real run from reset to each one, so no rule is true only because it can never apply |

**The agent side** is three agents in `.claude/agents/`:

| Agent | Job | May change |
| --- | --- | --- |
| `verifier` | Runs the script. For every failure: shrinks it (`shrink.js`), reads `docs/isa.md` to say which side is wrong, saves it in `regressions/` so it is replayed forever, and writes a finding. Closes coverage holes and mutant survivors | Tests, rules, cases and waivers only. Never the design |
| `verify-spec-reader` | Reads **only** `docs/isa.md`, never the Verilog or the simulator, and writes `formal/isa_spec.v`, the list of gaps in the document (`formal/spec_gaps.md`) and assembler examples (`spec_encodings.json`) | Its own three files |
| `verify-attacker` | Deep runs: hunts for a program that makes the two sides disagree, breaks a rule, or does what the document forbids | Nothing; it reports cases |

Why three: a check written by whoever wrote the design repeats the design's mistakes. The spec reader has never seen the Verilog, so when the proof says the two agree, they agree for independent reasons.

**`docs/isa.md` decides.** When the Verilog and the simulator disagree, neither is trusted: the document says who is right. When it does not say, that is a finding for both of us (`spec-gap`).

**VERIFIED** (the verdict in the report) needs: every stage passed, every instruction form exercised, every line reached, every mutant caught, no open bug. A hole may stay open only with a row in `waivers.md` giving a reason a reader can check.

| File | What |
| --- | --- |
| `verify.sh` | The stages |
| `simcheck.js`, `mutate.js`, `shrink.js`, `report.js` | Second lockstep and coverage; mutants; shrinking a failing case; the verdict and the report |
| `formal/engine_props.vh`, `formal/engine.sby`, `formal/equiv.ys` | The rules; the proof job; the equivalence proof |
| `formal/isa_spec.v`, `formal/spec_gaps.md`, `spec_encodings.json` | The spec reader's files. Nobody else edits them |
| `regressions/` | Saved cases, replayed in every run |
| `findings.md`, `waivers.md` | What was found; which holes are accepted, and why |

Tools: `node`, `iverilog`, `verilator`, and for the proof stages the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) (on the PATH or in `~/oss-cad-suite`).

# The 100 protocol programs

Written on the instruction set as it was on December 8, to find its limits (`isa-constraints.md`).

- `protocols/` holds 100 programs written for the instruction set as it is today (`docs/isa.md`, v1 with `mov`).
- `models.js` holds the devices and decoders that check them, written from each protocol's rules, not from the programs.
- `run.js` runs everything: `node verification/run.js` (about 50 s). Add a name filter to run some (`node verification/run.js uart_rx`), `--survivors` to list the broken copies that were not caught, `--md` for the table below, `--quick` to skip the broken copies.
- `isa-constraints.md` lists every limit of the instruction set these programs ran into, with the fix each one suggests.

## How each program is checked

This is the simplest check we have: the simulator in `tools/engine.js`, run with the chip's real input delay (`chipLat`). No Verilog and no FPGA yet.

1. **It assembles** and fits in 64 slots.
2. **It speaks the protocol.** A model reads the pins, or drives them, the way a real device would. For example: a UART receiver samples mid-bit; an I2C target acknowledges and stretches the clock; a flash chip answers Read ID and Read; a 1-Wire device answers reset and Read ROM. The check passes only if every byte arrives in order and every timing rule holds. Two examples of timing rules: every UART edge sits exactly on the bit grid, and I2C times meet the specification's minimums.
3. **Receivers are tried at -3%, 0 and +3% bit rate**, with frames back to back. Targets (SPI, I2C) are tried at their fastest clock and at a slow one.
4. **Broken copies.** Each program is re-run with one word changed. The changes are one more tick of delay, a `set` or `wait` to the other level, the other bit order, a jump to the next slot, or the other side-set value. The check has to notice. This shows the check can fail.

Each program's check is the `; check:` line at its top. It names the model and the settings.

## Results

All 100 pass. Broken copies caught: 1,327 of 1,699 logic changes (78%) and 315 of 1,539 one-tick delays (20%).

Most uncaught delay changes are still correct: one more tick on a 480 us 1-Wire reset, or on an event-driven target, stays within the protocol's limits. Most uncaught logic changes are at start-up, or are equivalent, for example a jump to the next slot when the next slot is the target anyway. `--survivors` lists them all. Four checks got stronger after reading their survivors: edge timing for UART, bus release for RS-485, every near-miss address for the I2C target, and a missing device for I2C read and 1-Wire reset.

Programs by kind (slots used, of 64):

| Kind | Programs |
| --- | --- |
| UART send (16) | 8N1, 8N2, 7N1, 6N1, 5N1, 8E1, 8O1, 7E1, 7O1, mark and space parity, highest bit first, inverted, 60 Mbaud top speed, 9-bit multidrop, MIDI out |
| UART receive (8) | 8N1, 7N1, highest bit first, inverted, 8E1 and 8O1 with parity checked on the chip, break / framing error, MIDI in |
| Framed serial (5) | DMX512, LIN, SBUS, RS-485 with driver enable, IrDA SIR |
| SPI (14) | modes 0-3, lowest bit first, 16-bit, 30 MHz write-only, flash / sensor transaction engine, SPI target, 74HC595, 74HC165, APA102, HX711, SSI encoder |
| I2C and two-wire (8) | write (standard, fast, with clock stretching), read, register read with repeated START, bus scan, I2C target with address match, TM1637 |
| 1-Wire (2) | reset / presence, transaction engine (Read ROM, Skip ROM + Convert) |
| LED and motor pulses (4) | WS2812, SK6812 RGBW, WS2811 400 kHz, DShot600 |
| Line codes (11) | Manchester (IEEE, Thomas), differential Manchester, biphase mark, NRZI, NRZI with USB bit stuffing, RZ, FM, MFM; Manchester and NRZI receive |
| Infrared (3) | NEC send and receive, Sony SIRC send |
| Other buses (13) | Wiegand send and receive, PS/2 device send and host receive, JTAG IDCODE, I2S, left-justified audio, HD44780 LCD, servo, stepper, quadrature out and in, DHT22 |
| Translators, no host (16) | UART to SPI, I2C, WS2812, 74HC595, Manchester; SPI target, I2C sensor, SPI flash, 1-Wire, NEC remote, PS/2 keyboard, Wiegand, quadrature, 74HC165, Manchester to UART; UART 9,600 to 115,200 baud bridge |

Mean 17.6 slots, median 16, largest 57 (`i2c_target`). Four programs need more than 32 slots.

## What this does not cover yet

- **The Verilog** is covered: `node verification/verilog.js` (in WSL, which has `iverilog`) replays every program on `src/polyglot_core.v` against the simulator, every register on every tick, with each program's own inputs (up to 20,000 ticks each). All 100 match.
- **Real devices.** Every device here is a model. The FPGA runs are the next step.
- **Host-side limits.** The models never stall the host link (`pull` always has data, `push` never loses a byte).

## Every program

| Program | Slots | .div | Broken copies caught | Result |
| --- | --- | --- | --- | --- |
| `apa102` | 16 | 2 | 18/34 | pass |
| `biphase_mark_tx` | 29 | 6 | 41/52 | pass |
| `dht22` | 18 | 300 | 10/28 | pass |
| `diff_manchester_tx` | 29 | 6 | 41/52 | pass |
| `dmx512_tx` | 19 | 12 | 16/29 | pass |
| `dshot600` | 18 | 5 | 25/30 | pass |
| `flash_to_uart` | 24 | 26 | 16/39 | pass |
| `fm_tx` | 8 | 6 | 8/13 | pass |
| `hc165` | 9 | 2 | 8/22 | pass |
| `hc165_to_uart` | 15 | 26 | 10/27 | pass |
| `hc595` | 9 | 2 | 11/22 | pass |
| `hd44780_4bit` | 13 | 60 | 8/22 | pass |
| `hx711` | 11 | 60 | 11/25 | pass |
| `i2c_read` | 31 | 60 | 35/79 | pass |
| `i2c_reg_read` | 47 | 60 | 50/121 | pass |
| `i2c_scan` | 19 | 60 | 16/41 | pass |
| `i2c_target` | 57 | 6 | 47/99 | pass |
| `i2c_to_uart` | 36 | 16 | 13/52 | pass |
| `i2c_write` | 24 | 60 | 25/59 | pass |
| `i2c_write_fast` | 24 | 16 | 24/59 | pass |
| `i2c_write_stretch` | 24 | 60 | 23/59 | pass |
| `i2s_left_justified_tx` | 24 | 12 | 28/60 | pass |
| `i2s_tx` | 27 | 12 | 33/67 | pass |
| `irda_sir_tx` | 14 | 391 | 18/25 | pass |
| `jtag_idcode` | 27 | 6 | 31/65 | pass |
| `lin_tx` | 16 | 125 | 14/26 | pass |
| `manchester_ieee_tx` | 18 | 6 | 24/31 | pass |
| `manchester_rx` | 16 | 6 | 12/29 | pass |
| `manchester_thomas_tx` | 18 | 6 | 24/31 | pass |
| `manchester_to_uart` | 19 | 6 | 15/31 | pass |
| `mfm_tx` | 29 | 6 | 41/52 | pass |
| `midi_in` | 5 | 96 | 3/9 | pass |
| `midi_out` | 6 | 96 | 6/11 | pass |
| `nec_rx` | 13 | 3375 | 9/23 | pass |
| `nec_to_uart` | 26 | 390 | 17/40 | pass |
| `nec_tx` | 30 | 3375 | 27/48 | pass |
| `nrzi_rx` | 23 | 6 | 27/42 | pass |
| `nrzi_stuffed_tx` | 39 | 6 | 47/67 | pass |
| `nrzi_tx` | 24 | 6 | 31/42 | pass |
| `onewire_reset` | 12 | 60 | 4/11 | pass |
| `onewire_to_uart` | 27 | 60 | 14/33 | pass |
| `onewire_txn` | 31 | 60 | 13/33 | pass |
| `ps2_device_tx` | 20 | 300 | 30/48 | pass |
| `ps2_host_rx` | 13 | 60 | 10/24 | pass |
| `ps2_to_uart` | 17 | 26 | 10/31 | pass |
| `quadrature_rx` | 5 | 60 | 4/7 | pass |
| `quadrature_to_uart` | 12 | 26 | 8/19 | pass |
| `quadrature_tx` | 19 | 60 | 16/35 | pass |
| `rs485_tx` | 14 | 26 | 9/19 | pass |
| `rz_tx` | 10 | 6 | 13/17 | pass |
| `sbus_tx` | 29 | 30 | 41/51 | pass |
| `servo_pwm` | 13 | 60 | 10/17 | pass |
| `sirc_tx` | 30 | 3600 | 28/51 | pass |
| `sk6812_rgbw` | 12 | 3 | 13/18 | pass |
| `spi_16bit` | 16 | 2 | 17/40 | pass |
| `spi_flash` | 23 | 2 | 17/51 | pass |
| `spi_mode0` | 12 | 2 | 10/30 | pass |
| `spi_mode0_lsb` | 12 | 2 | 10/30 | pass |
| `spi_mode1` | 12 | 2 | 13/30 | pass |
| `spi_mode2` | 12 | 2 | 10/30 | pass |
| `spi_mode3` | 12 | 2 | 12/30 | pass |
| `spi_target` | 14 | 1 | 7/23 | pass |
| `spi_target_to_uart` | 13 | 26 | 8/23 | pass |
| `spi_write_fast` | 9 | 1 | 8/22 | pass |
| `ssi_encoder` | 13 | 60 | 15/30 | pass |
| `stepper` | 8 | 60 | 5/12 | pass |
| `tm1637` | 18 | 60 | 11/42 | pass |
| `uart_baud_bridge` | 16 | 26 | 11/25 | pass |
| `uart_rx_7n1` | 10 | 26 | 11/18 | pass |
| `uart_rx_8e1` | 22 | 26 | 20/34 | pass |
| `uart_rx_8n1` | 5 | 26 | 3/9 | pass |
| `uart_rx_8o1` | 23 | 26 | 21/36 | pass |
| `uart_rx_break` | 7 | 26 | 4/10 | pass |
| `uart_rx_inverted` | 15 | 26 | 19/27 | pass |
| `uart_rx_msb` | 5 | 26 | 3/9 | pass |
| `uart_to_hc595` | 14 | 26 | 9/25 | pass |
| `uart_to_i2c` | 27 | 16 | 9/38 | pass |
| `uart_to_manchester` | 22 | 6 | 23/36 | pass |
| `uart_to_spi` | 14 | 26 | 8/25 | pass |
| `uart_to_ws2812` | 31 | 6 | 20/48 | pass |
| `uart_tx_5n1` | 7 | 26 | 6/11 | pass |
| `uart_tx_6n1` | 7 | 26 | 6/11 | pass |
| `uart_tx_7e1` | 18 | 26 | 23/32 | pass |
| `uart_tx_7n1` | 7 | 26 | 6/11 | pass |
| `uart_tx_7o1` | 18 | 26 | 23/32 | pass |
| `uart_tx_8e1` | 18 | 26 | 23/32 | pass |
| `uart_tx_8m1` | 7 | 26 | 7/13 | pass |
| `uart_tx_8n1` | 6 | 26 | 6/11 | pass |
| `uart_tx_8n2` | 7 | 26 | 7/12 | pass |
| `uart_tx_8o1` | 18 | 26 | 23/32 | pass |
| `uart_tx_8s1` | 7 | 26 | 8/13 | pass |
| `uart_tx_9bit` | 14 | 26 | 14/25 | pass |
| `uart_tx_inverted` | 15 | 26 | 18/26 | pass |
| `uart_tx_max_speed` | 6 | 1 | 6/11 | pass |
| `uart_tx_msb` | 6 | 26 | 6/11 | pass |
| `wiegand_rx` | 20 | 300 | 15/34 | pass |
| `wiegand_to_uart` | 25 | 26 | 19/41 | pass |
| `wiegand_tx` | 22 | 3000 | 16/34 | pass |
| `ws2811_400k` | 12 | 3 | 13/18 | pass |
| `ws2812` | 12 | 3 | 7/18 | pass |
