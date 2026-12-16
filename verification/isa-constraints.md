# Instruction set limits found by 100 programs

Written on 2026-12-08 from the programs in `verification/protocols/`. Every program passes on the simulator. Each limit below says which programs hit it, what it cost them, and the smallest change that would remove it. The numbers come from those programs; run `node verification/run.js` to check them.

The rule in `CLAUDE.md` still applies: the instruction set changes only when a test shows a need. This file is the evidence. Freeze is 2026-12-13; decide together.

## The limits, most programs first

| # | Limit | Programs that hit it | What it cost |
| --- | --- | --- | --- |
| 1 | No way to test a bit of OSR. The only branch on data is `jmp b`, and b comes only from `in` or a timed `wait` on a pin | 15: every line code (Manchester ×2, differential Manchester, biphase mark, NRZI, NRZI stuffed, MFM), inverted UART, SBUS, IrDA, NEC, SIRC, Wiegand, quadrature out, `uart_to_manchester` | Each bit goes out to a scratch pin (pin 7), waits 2 ticks for the input delay, and is read back with `wait 1, scr, 1`. That costs a pin, 2 slots and 3 ticks a bit |
| 2 | No parity or XOR | 8: UART 8E1, 8O1, 7E1, 7O1 send; 8E1, 8O1 receive; SBUS; PS/2 | Parity so far is kept in the program counter: two copies of the bit loop. 8N1 send is 6 slots, 8E1 is 18; receive goes from 5 to 22. LIN, DShot, Wiegand and NEC need the host to work out parity, checksums or inverted bytes |
| 3 | Delays stop at 31 ticks (15 with side-set), and there are only two counters | 15 need delay loops: 1-Wire ×3, DHT22, DMX512, LIN, NEC, SIRC, servo, WS2812 ×3 (for the reset), Wiegand, baud bridge, `uart_to_ws2812` | A loop costs 2 slots and one of the two counters. Then x and y are both busy, so other counts get parked in ISR (`apa102`, `spi_flash`, `onewire_txn`, `rs485_tx`) or unrolled as a row of jumps (`nec_to_uart`). **Not attempted:** IR with a 38 kHz carrier needs a bit counter, a byte counter and a carrier counter |
| 4 | Side-set halves the delay limit (31 to 15) | 6 translators: `uart_to_spi`, `uart_to_i2c`, `i2c_to_uart`, `uart_to_hc595`, `hc165_to_uart`, `flash_to_uart` | A UART bit needs `[19]` or `[31]`, so these drive the clock with `set` (1 slot and 1 tick per clock edge) instead of side-set |
| 5 | No call and return | 8: `i2c_reg_read` (byte loop twice), `dmx512_tx` (frame twice), `i2s_tx` and `i2s_left_justified_tx` (word loop four times), `uart_to_ws2812` (bit loop three times), `sirc_tx`, `nec_tx`, `jtag_idcode` | Shared code is written out again: `i2c_reg_read` is 47 slots, of which about 9 are a second copy of the byte loop |
| 6 | OSR is 8 bits and refilling it takes a tick | `dshot600`, `nec_tx`, `sirc_tx`, `uart_tx_9bit`, I2S | Frames longer than 8 bits need a `pull` in the middle, which stretches one bit. DShot was rewritten so the `pull` hides in one bit's low time. NEC's 0 space is 10% long at each byte boundary, and SIRC's 7th mark is one tick long. **Not attempted:** RC5 (14-bit Manchester has no slack to hide the `pull` in) |
| 7 | No compare | `i2c_target` | Matching its own address bit by bit takes 34 of its 57 slots: 4 per 0 bit, 5 per 1 bit (`jmp b` has no "jump if 0") |
| 8 | Inputs arrive 2 ticks late (3 at `.div 1`) | Bugs the tests found: `ssi_encoder` took its own stale data bit for "encoder ready"; `dht22` sampled late at 10 us ticks (the 4 ticks between bytes plus the delay overran the sensor's 50 us low); every read-back must come 2 ticks after the `out` | Programs need extra waits and finer ticks. DHT22 went from `.div 600` to `.div 300` |
| 9 | One engine cannot listen while it sends | Every translator | Measured: the sender must leave 2 idle bit times for `uart_to_spi`, 6 for `uart_to_manchester` and 8 for `uart_to_i2c`. An SPI controller feeding `spi_target_to_uart` must leave 250 ticks between bytes. `uart_to_ws2812` can drive one LED only: a chain needs all its bytes without a gap longer than 50 us |
| 10 | No inverted `out` or `in` | `uart_tx_inverted`, `uart_rx_inverted`, SBUS, IrDA, `nrzi_rx` | Send goes through the read-back of row 1. Receive shifts in from two pins held at 0 and 1: 2 pins and 2 slots |
| 11 | `ctl` (including `mov`) has no delay field | `rs485_tx`, `dmx512_tx`, `lin_tx` | A `mov` inside a timed bit makes that bit one tick long (RS-485: 21 ticks instead of 20) |
| 12 | No "wait for either pin" (`wait change` was cut on 2026-11-28) | `wiegand_rx`, `wiegand_to_uart` | Polling two pins with 1-tick timed waits: 5 slots, and up to 5 ticks late |
| 13 | Small gaps: no `nop`, no shift, no clear for ISR | 26 use `jmp` to the next slot as a `nop` (some only to spend ticks with a delay); `uart_rx_7n1` shifts in a 0 from a pin held low; `i2c_scan` shifts OSR with an `out` to a scratch pin; `wiegand_to_uart` clears ISR with `mov isr, x` while x is 0 | One slot each, and a spare pin in two of them |
| 14 | Pins float until the program drives them | `hc595`, `manchester_rx`, `nrzi_rx` | Until the program's first `set`, an output pin is not driven; slot 0 is the side-set setup when `.side` is used. In the simulator every pin reads 1 before the first tick: a 74HC595 sees a clock edge at reset, and idle-low receivers start on nothing unless they `wait 0` first. On the chip, `pin_sync.v` has no reset and flushes while reset is held, so the engine sees the real levels; but those float unless the board pulls them. Put pull-ups or pull-downs on the board for clock and select lines |

The largest program is 57 slots (`i2c_target`), and four need more than 32. Memory size was never the limit; the rows above were.

## Done on 2026-12-08 (branch `sandbox/verification`)

In `src/polyglot_core.v` and `tools/engine.js` together: ctl 4 `out b`, ctl 5 `mov b, par` with the parity bit, `mov` source 5 = zero, `in ..., inv`, ctl 12 `cmp isr, y`, ctl 8 `call` / ctl 11 `ret`.

- **Size (yosys, engine only):** 3,037 to 3,241 generic cells (+6.7%), 1,123 to 1,130 flip-flops. Timing is not measured yet; that needs a chip build.
- **Tests:** `bash test/run.sh` passes. The 400 random programs now use the new encodings, and 62 of 62 broken copies are caught (11 of them are new).
- **The 100 programs:** all pass on the simulator, and all match the Verilog on every register, every tick (`node verification/verilog.js`, 445,568 ticks).
- **Programs rewritten so far:** `uart_tx_8e1` (18 to 13 slots), `manchester_ieee_tx` (18 to 17 slots, and no scratch pin), `i2c_target` (57 to 32 slots). The other programs still use the old workarounds.

Not done: the delay scale and the second engine.

## Changes that would remove them

Ordered by how many programs each helps. All but the last two fit in encodings that are free today (`docs/isa.md`: ctl sub-operations 4-6, 8, 11-15; `mov` sources 5-7; spare bits in `in`, `out` and `wait`).

| Change | Removes | Programs helped | Cost |
| --- | --- | --- | --- |
| **ctl 4: `out b, lsb\|msb`**: shift one OSR bit into b, no pin | Row 1, and most of row 10 for sending | 15, with a pin back and 3 ticks a bit saved | A mux into b. No change to existing programs |
| **Parity bit**: toggled by every bit through `out`, `in` and ctl 4, cleared by `pull`, `push` and `mov`; ctl 5 copies it to b | Row 2 | 8 programs about half the size (8E1 send 18 to about 9, receive 22 to about 11) | 1 flip-flop and a gate |
| **Delay unit**: a setting (in the side-set setup word, or a new ctl) that multiplies every delay by 1, 8 or 64 | Rows 3 and 4 | 15 lose their delay loops; side-set becomes usable with UART timing; a carrier for IR becomes possible | A small counter |
| **`call` / `ret`**, one level: ctl 6 and 8 | Row 5 | 8 programs; `i2c_reg_read` 47 to about 38, the I2S programs about a third smaller | A 6-bit register |
| **Compare**: ctl 11 sets b = (ISR == y) | Row 7 | I2C and SPI targets, and any command decoder | An 8-bit comparator |
| **`in ..., inv`** (spare bit in `in`) | Row 10 for receiving | 3 programs, 2 pins each | An inverter |
| **`mov` source 5 = 0** | Clears ISR or OSR (row 13) | Small | Nothing: a constant |
| Refill OSR as it empties, in the same tick | Row 6 | 5 programs; RC5 becomes possible | More logic; the host queue must be ready |
| A second engine (task Y-15) | Row 9 | Every translator: no gaps needed | The largest cost. The chip build uses 12% of 8x4 today |

If only one change makes the freeze, take ctl 4, `out b`. It helps the most programs, frees a pin, uses an encoding nobody uses, and every existing program and test runs unchanged.

## Not an instruction set problem: one tool bug

`tools/engine.js` rejects files with Windows line endings. Every line fails with `unknown instruction ";"`, because `.` in the comment-stripping pattern does not match `\r`. It happened here when a script saved two programs with CRLF endings. The fix is to strip `\r` before assembling. That file is Rohan's: tell him, don't edit it.

## Protocols not attempted, and why

| Protocol | Blocked by |
| --- | --- |
| CAN | A 15-bit checksum (CRC) worked out on the chip (row 2); arbitration needs reading back while sending |
| USB, Ethernet | Cut on 2026-11-28 with the checksum unit and line coder |
| SWD | Parity of a 32-bit word (row 2), and a turnaround cycle in each direction |
| IR with a 38 kHz carrier | Three counters at once (row 3) |
| RC5 | 14-bit Manchester with no slack to refill OSR (row 6) |
| Full-duplex UART | One engine (row 9) |
