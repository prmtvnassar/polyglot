# Building the UART transmitter from logic gates

This implements REF-01 and the RTL part of INF-07. The code is in
[uart_tx.v](../src/uart_tx.v); the [board guide](../fpga/tang_mega_138k/README.md)
gets it onto the Tang Mega 138K Dock. Start with the reasoning below, then read
the RTL alongside it. This reference is a known-good circuit for comparing and
testing the later programmable engine. It does not decide the engine's ISA.

## 1. Start with what the wire must do

UART sends a byte over one wire. With **8N1**, the wire is normally high, goes low
for a start bit, carries eight data bits starting with bit 0, then stays high for
one stop bit. Each of these ten slots lasts the same amount of time.

For ASCII `U`, hexadecimal `55`, the chronological wire values are:

| Slot | Idle | Start | d0 | d1 | d2 | d3 | d4 | d5 | d6 | d7 | Stop |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Wire | 1 | 0 | 1 | 0 | 1 | 0 | 1 | 0 | 1 | 0 | 1 |

This is why `U` makes a useful first hardware test: its data bits alternate,
making the bit period easy to recognize with a logic analyzer. The reusable
transmitter accepts all 256 possible bytes; only the board demo supplies `U`.

## 2. Gates need memory to produce a sequence

AND, OR and NOT gates calculate an answer from their current inputs. They do not
remember which bit was transmitted last. A **flip-flop** stores one bit and
changes its stored value on a clock edge. Several flip-flops form a register.

Think of every clock edge as a simultaneous photograph: all registers choose
their next value from the old photograph. The `<=` assignments in the clocked
Verilog blocks express this. The two blocks run together; the timer is not a
software function that runs before the transmitter.

We need to remember the byte, time the next change, and know when the frame ends.
Begin with those requirements, rather than with a long list of named states.

## 3. Turn time into a count

The Dock's reference clock is 50 MHz: one clock period is 20 ns. To send around
115200 bits per second:

```text
clocks per bit = round(50,000,000 / 115,200) = 434
actual baud   = 50,000,000 / 434            = 115,207.37
bit duration  = 434 * 20 ns                = 8.680 us
baud error    = +0.0064% before oscillator error
```

Load the timer with **433**, then count down. After the accepting edge, 433
subsequent edges bring it to zero; the next edge changes TX. Thus each wire bit
lasts exactly 434 clock periods. Loading 434 instead would make every bit one
clock too long.

Nine bits can represent 0 through 511, so the timer needs nine flip-flops. A
general 32-bit counter would represent values we never need. `CLKS_PER_BIT` is
a **build-time parameter**: another baud rate means rebuilding. A runtime baud
register and its host interface would cost additional gates. Runtime control
belongs in the later engine/host design if its requirements justify that cost.

The timer has just two choices: reload 433 or subtract one. While idle it keeps
reloading the same value. This avoids a third choice, "hold the old timer", and
lets synthesis simplify the selector gates. Its stored value does not toggle
while idle, although the clock tree still consumes power.

## 4. Move the data instead of building a bit selector

A shift register is a row of flip-flops wired so each can copy its neighbor.
Moving the byte right exposes its next bit at position 0. This avoids needing a
separate variable-index selector to choose among eight stored data bits.

The first working version used a 4-bit counter to count ten frame slots. Its
source remains in [the comparison baseline](../test/area/uart_tx_counted.v).
We then asked: can the data register also tell us where the frame ends?

Load **one marker bit followed by the byte**: `{1'b1, data}`. The marker starts
in bit 8. Shift in zeros from the left. No matter what the byte contains, the
register cannot become zero until the marker leaves. This handles `00` without
mistaking its eight zero data bits for the end of a frame.

| Time after accepting a byte | What TX changes to | What remains in the shift register | Busy |
| --- | --- | --- | --- |
| 0 bit periods | Start, 0 | Marker followed by eight data bits | 1 |
| 1 bit period | d0 | Marker followed by seven data bits | 1 |
| 8 bit periods | d7 | Only the marker, `000000001` | 1 |
| 9 bit periods | Marker, 1: the stop bit | All zeros | 1 |
| 10 bit periods | Still 1 | All zeros | 0 |

The last row matters: **empty register does not mean the stop bit has finished**.
We wait until the next timer expiry before clearing busy. Clearing busy as soon
as the marker leaves could let the next start bit shorten the stop bit.

TX gets its own flip-flop. Its output goes to the pin directly, keeping a
multi-gate decoding circuit out of the serial output path. The register count at
divisor 434 is now:

| Remembered information | Flip-flops |
| --- | --- |
| Eight data bits plus marker | 9 |
| Bit timer | 9 |
| TX level | 1 |
| Busy flag | 1 |
| **Total reusable core** | **20** |

## 5. Define what happens at awkward moments

- An input byte is accepted on a rising edge only when `rst_n=1`, `send=1`, and
  busy was 0 just before that edge. The byte is copied into the register then.
- Changing the input byte afterward cannot corrupt the accepted frame.
- A request while busy is ignored, including on the edge that completes the stop
  bit. There is no hidden queue. A held request is accepted on the next edge.
- Holding send high produces repeated frames with one idle clock between them.
  At divisor 434 this adds about 0.023% to the ten-bit frame time.
- Reset is synchronous and active low: the next clock edge aborts any frame,
  makes TX high, clears busy/data storage, and reloads the timer.
- The chip wrapper gates new requests with `ena`; deselection lets a frame that
  was already accepted finish. All unused outputs are explicitly zero.

The chip's byte and send pins are **synchronous inputs**. An external host must
meet clock setup/hold timing. Do not attach an asynchronous pushbutton directly
to SEND and expect a reliable handshake. Today's board wrapper supplies a
constant byte/request internally and synchronizes reset release in two stages.
FPGA initialization is used only in that board reset wrapper.

## 6. Measure before claiming that it is smaller

Both implementations pass the same byte/frame contract. With the same Yosys
version and pinned IHP SG13CMOS5L typical library, the standalone generic-byte
cores measured as follows. See [area.md](area.md) for reproduction and limits.

| Version | Flip-flops | Generic logic cells | Mapped cell area | Schematic MOS instances |
| --- | --- | --- | --- | --- |
| First, explicit frame counter | 22 | 50 | 1901.3778 um^2 | 1230 |
| Marker plus simplified timer | 20 | 45 | 1749.0816 um^2 | 1140 |

That is approximately **8.0% less mapped cell area and 7.3% fewer schematic MOS
instances** in this experiment. The marker alone initially added logic; the
timer simplification made the combined result worthwhile. A flip-flop costs
more than a small gate, so a raw cell count cannot answer the transistor question.

These are pre-layout logic measurements, not the final chip transistor count.
Clock buffers, tie cells, pads, physical repairs and timing-driven resizing are
excluded. This is the smaller of the two implementations measured here, not a
proof of a globally minimal UART. FPGA LUT counts are a separate measurement.

## 7. Try to break the circuit

The [exhaustive testbench](../test/uart_tx_tb.sv) sends every byte at divisors
1, 2, 3, 16 and 434. It checks each clock of the start/data/stop waveform, changes
input data mid-frame, sends requests while busy, holds send high, and resets in
each of the ten frame slots. The baseline gets the same 434-clock test.

The [chip-pin tests](../test/test.py) check pin directions, selection, reset,
and a receiver using its own nominal baud with +/-2% bit-period offsets and
different sampling phases. That is evidence for those cases, not a universal
UART tolerance guarantee. These tests also work on the ASIC gate netlist.

The [board testbench](../test/uart_demo_tb.sv) decodes eight `U` bytes across
FPGA startup and an asynchronous reset. Physical testing still checks things a
simulation cannot establish: the real board revision, oscillator, USB bridge,
pin connections, and actual programming result.

## 8. Practice deriving it yourself

On paper, transmit `00` and follow the marker until the stop bit finishes. Then
try `FF`. Explain why neither value can stop early. Finally change the clock to
27 MHz and calculate the new divisor, timer width and baud error before editing
anything. If you can predict those changes, you understand the circuit beyond
its Verilog spelling.
