# Verification sandbox: 100 protocols on the current instruction set

Branch `sandbox/verification`. Nothing here changes the engine, the simulator or `firmware/`.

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
