# Verification report

Written by `bash verification/verify.sh full` on 2026-12-25, on commit `8343c21`. Do not edit by hand: the next run rewrites it.

**Verdict: NOT VERIFIED.**

- open finding F-14: `chipLat` in `tools/engine.js` (`1 + ceil(2 / div)`) says a pin is seen 2 ticks late at every divider of 3 or more. The chip sees it 1 tick late when the change comes right after a tick, which is always so for a pin the engine drives itself. Both can happen, so tests must try both. For Rohan: rename it to say it is the latest case, add `ceil(3 / div)` as the earliest, and run `programs.test.js` at both. `spi_to_uart` passes at both (checked by hand). Lockstep cannot see this: it feeds the Verilog pin values the simulator has already delayed
- open finding F-16: A label after the last instruction of a full 64-word program gets address 64, which spills into other bits with no error: `jmp end` becomes `0040` (`jmp x--, 0`), `jmp y--, end` becomes `00C0` (`jmp b, 0`), `call end` becomes `E840`. For Rohan: refuse a jump to address 64 or more. `docs/isa.md` section 4: "5-0: address"
- open finding F-17: A pin named `b` changes what a line means: `.pin b 3` then `out b, lsb` assembles to `E400` (`out b`, no pin moves) with no error. For Rohan: refuse `b` as a pin name. `docs/isa.md` section 11: "A v0 program assembles to the same words"

How the loop works, and what each method means: [verification/README.md](../verification/README.md).

## What was checked

| Method | Result | Numbers | Seconds |
| --- | --- | --- | ---: |
| Lint | PASS | no warnings in 3 files (Verilator -Wall) | 0 |
| Lockstep on Icarus, hand-written broken copies, control, pin cleaning | PASS | 62 of 62 broken copies caught; 3000 random programs and every firmware program match on Icarus | 50 |
| Second lockstep with live rules and functional coverage (Icarus) | PASS | 2108 cases, 1849817 ticks, 0 mismatches, 0 rules broken; 123 of 123 instruction forms | 102 |
| Formal proof of the rules (SymbiYosys) | PASS | 37 rules proven for every program, state and input, including every register against isa_spec.v; 17 of 17 reach points reached | 92 |
| Assembler against examples from docs/isa.md | PASS | 31 of 31 examples worked out from docs/isa.md assemble to the same words | 0 |
| Lockstep on a second simulator with line coverage (Verilator) | PASS | 2108 cases, 1849817 ticks, 0 mismatches, 0 rules broken; 123 of 123 instruction forms; 42 of 42 line points | 32 |
| 100 protocol programs against device models, then on the Verilog | PASS | 100 of 100 programs pass against device models, at the latest and the earliest pin delay of the chip; all match the Verilog tick by tick | 11 |
| Equivalence of the Verilog and its synthesized gates (Yosys) | PASS | 1190 points (every flip-flop and output) proven equal between the Verilog and its synthesized gates | 11 |
| Automatic mutants of the Verilog | PASS | 80 mutants tried of 286: 79 caught by lockstep, 1 more by simcheck, 0 more by the proofs, 0 survived | 141 |
| Every mutant against the formal proofs alone | PASS | 286 of 286 mutants caught by the proofs alone, with no simulation; 32 different rules caught them | 112 |
| Whole chip through its pins (cocotb) | PASS | TESTS=3 PASS=3 FAIL=0 through the chip pins and the loader (cocotb) | 3 |
| Chip build: timing, layout rules, gate-level test | See GitHub | The `gds` workflow runs these on every push | |

## The gates

| Gate | Met? |
| --- | --- |
| Every stage passed | Yes |
| Every instruction form exercised | 123 of 123 |
| Every line of the Verilog reached | 42 of 42 coverage points |
| Every mutant caught | 80 of 80 tried (286 possible): 79 by lockstep, 1 more by simcheck, 0 more by the proofs, 0 survived |
| No open bug | **No** |

## Open findings

| ID | Kind | What | Evidence |
| --- | --- | --- | --- |
| F-01 | spec-gap | Reserved `ctl` sub-operations 6 and 13 to 15: the simulator stops, the Verilog runs a step that does nothing. `docs/isa.md` section 11 records both behaviours instead of choosing one. No test generates these words, so nothing fails. Decide one behaviour at the freeze | `spec_gaps.md` G-23; `src/polyglot_core.v` `default: ;` against `tools/engine.js` `default: stall = true; halted = true` |
| F-02 | spec-gap | `docs/isa.md` does not give the bits of the side-set set-up word (`ctl` 10). So the proof against the document cannot check how side-set is switched on. Two rules written from the assembler's layout (`s_setup_loads`, `s_setup_writes_new_pin`) and lockstep cover it meanwhile. Needs one sentence: bit 4 on, bit 3 open drain, bits 2-0 pin | `spec_gaps.md` G-01, G-34 |
| F-03 | spec-gap | `docs/isa.md` has out-of-date sentences: `mov` "simulator only", the six December additions "have no meaning in the Verilog", "45 broken copies", `spi_to_uart` "skipped until the Verilog has `mov`" | `spec_gaps.md` G-26, G-27 |
| F-04 | spec-gap | `push` sets the received-bit count to 0. Both implementations do it; the document only says `push` clears the receive register. The proof uses the implementations' behaviour here | `spec_gaps.md` G-38; found by rule `c_icnt`, word `C001` |
| F-05 | spec-gap | `out` with `od` and `pair` together: both implementations ignore `pair`; the document shows the flags only apart, and read literally says pin+1 is driven. The assembler refuses the line, so no program has it. The proof skips this word | `spec_gaps.md` G-16; found by rules `c_pin_oe`, `c_pin_out`, word `6C30` |
| F-08 | spec-gap | 31 more places where `docs/isa.md` is silent or unclear (shift directions, what `out` does with nothing left to send, the timed wait's tick count, `pull x`/`pull y` bits, `bits n` above 8, `pair` and `both` on pin 7). In each, the spec reader's most literal reading matched the Verilog in the proof, or the case is skipped as undefined. Worth one sentence each before the freeze | `spec_gaps.md`, all rows |
| F-14 | bug-simulator | `chipLat` in `tools/engine.js` (`1 + ceil(2 / div)`) says a pin is seen 2 ticks late at every divider of 3 or more. The chip sees it 1 tick late when the change comes right after a tick, which is always so for a pin the engine drives itself. Both can happen, so tests must try both. For Rohan: rename it to say it is the latest case, add `ceil(3 / div)` as the earliest, and run `programs.test.js` at both. `spi_to_uart` passes at both (checked by hand). Lockstep cannot see this: it feeds the Verilog pin values the simulator has already delayed | Attacker, 2026-12-25. Measured on `polyglot_core.v` with `pin_sync.v`: 3, 2, 1, 1, 1, 1 ticks at dividers 1, 2, 3, 5, 26, 300 |
| F-16 | bug-assembler | A label after the last instruction of a full 64-word program gets address 64, which spills into other bits with no error: `jmp end` becomes `0040` (`jmp x--, 0`), `jmp y--, end` becomes `00C0` (`jmp b, 0`), `call end` becomes `E840`. For Rohan: refuse a jump to address 64 or more. `docs/isa.md` section 4: "5-0: address" | Attacker, 2026-12-25; reproduced |
| F-17 | bug-assembler | A pin named `b` changes what a line means: `.pin b 3` then `out b, lsb` assembles to `E400` (`out b`, no pin moves) with no error. For Rohan: refuse `b` as a pin name. `docs/isa.md` section 11: "A v0 program assembles to the same words" | Attacker, 2026-12-25; reproduced |
| F-18 | spec-gap | `docs/isa.md` section 1 calls `b` "The last bit that was read from a pin". A timed `wait` and `cmp` also set it, and `out b` and `mov b, par` do too (section 11). A timed `wait 0` that succeeds sets `b` to 1 while the pin reads 0 | Attacker, 2026-12-25 |
| F-19 | check-gap | The chip wrapper `src/project.v` is barely checked: only lint and three chip tests cover it; the proofs, mutants and lockstep cover the engine alone. Five bugs planted in it passed the chip test: divider high byte lost, stop ignored, a push overwriting an unread byte, load address not reset, drive switches of pins 6 and 7 swapped. The real file behaved correctly on all of these. Belongs with task Y-10 | Attacker, 2026-12-25 |
| F-20 | check-gap | While reset is held with `run` = 1, the engine still pulses `tx_pop` and `rx_push`, and the rules do not look during reset. Harmless in today's `project.v`, where reset clears `run`. Settle it with the real host link (D-02) | Attacker, 2026-12-25 |

Closed findings: 8. All of them: [verification/findings.md](../verification/findings.md).

## Gaps in the written instruction set

The independent spec reader found 44 places where `docs/isa.md` is silent, unclear or out of date. In 2 of them the proof uses what the Verilog and the simulator both do, because the document does not say. The list: [verification/formal/spec_gaps.md](../verification/formal/spec_gaps.md).

## Waivers in use

None.

## Run it yourself

```bash
bash verification/verify.sh quick   # about 1 minute
bash verification/verify.sh full    # about 10 minutes, rewrites this file
```
