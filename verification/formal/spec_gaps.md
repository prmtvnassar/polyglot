Read: `docs/isa.md`, first heading "# Stage 1: the engine we are building", 300 lines.

# Gaps in docs/isa.md

Written by the independent spec reader. It read `docs/isa.md` and nothing else about the design.

- Each row is a place where the document is silent, unclear, stale, or says two things.
- "Model" is what `verification/formal/isa_spec.v` does there. "unspec" means the model raises its `unspec` output, so the checker skips that step.
- "Closes it" is a sentence that, added to the document, would end the question. The team decides what the sentence should say; the examples only show the shape.
- Kinds: **silent** (nothing written), **unclear** (two readings fit), **contradiction** (two sentences disagree), **stale** (the sentence is out of date).

## Instruction encodings the document does not give

| Id | Where, and the sentence | Kind | Model | Closes it |
| --- | --- | --- | --- | --- |
| G-01 | Section 11, ctl 10: "Side-set: on, pin, open drain" | silent | No operand bits are given for "on", "pin" or "open drain". The model raises unspec on every ctl 10 and leaves the three side-set settings as they are. So turning side-set on is not checked. No `.side` example in `spec_encodings.json` | "Ctl 10 operand: bit _ = on, bit _ = open drain, bits 2-0 = pin; the other bits are 0." |
| G-02 | Section 11: "`pull x`, `pull y` \| `pull` bits 2-1" | silent | Which value means `x` and which `y` is not written. The model takes 01 = `x`, 10 = `y` (the numbers `mov` uses: 1 `x`, 2 `y`), and unspec for 11. No `pull x` or `pull y` example in `spec_encodings.json` | "`pull` bits 2-1: 00 send register, 01 `x`, 10 `y`, 11 not used." |
| G-21 | Section 4: "Bits not listed must be 0." | silent | The document does not say what the engine does when they are not 0. The model raises unspec: `wait` bits 7-5, `set` bits 7-6, `out` bit 6, `in` bits 7-6, `pull`/`push` bits 7-3, `push` bits 2-1, `mov dst, src` bits 7, 3, 2 and sources 6-7. It also treats unused ctl operand bits this way (ctl 4 all but bit 3, ctl 5, 9, 11, 12 all bits, ctl 7 bits 7-4, ctl 8 bits 7-6); section 11 does not say they must be 0 | "The engine ignores bits that are not listed." or "... the result is not defined." And one line per ctl sub-operation saying which operand bits are used |
| G-22 | Section 4: "4-3: mode (00 low, 01 high, 10 let go)"; section 11: "`set` 2 and one mode" | silent | Mode 11 has no meaning. unspec | "`set` mode 11 does nothing." (or what it does) |
| G-23 | Section 11, ctl 6, 13-15: "The Verilog gives them no meaning (they run as a step that does nothing); the simulator stops on them" | contradiction | Two behaviours are named for the same words. unspec | One behaviour for both, for example "Reserved sub-operations take one tick and change nothing." |
| G-24 | Section 11, ctl 7: "Send only n bits from OSR (with `rep`)" | silent | The range of n is not given. The model sets the bits-to-send count to n for 0-15 and raises unspec above 15. With n from 9 to 15 the model sends the filler bits of G-04 after the 8 real ones | "n is 1 to 8." and what 0 and 9 or more do |

## What an instruction does

| Id | Where, and the sentence | Kind | Model | Closes it |
| --- | --- | --- | --- | --- |
| G-03 | Section 11, parity row: "Flipped by every bit that `out`, `out b` and `in` move" | unclear | Reading 1: every moved bit flips it, whatever its value. Reading 2: only a 1 flips it (true parity). The model takes reading 2: parity = parity XOR the bit. With `in ..., inv` the bit is the inverted one. With `out ..., od` the bit is the send-register bit | "The parity bit flips each time a 1 is moved." |
| G-04 | Section 4: "Put the next bit of the send register on the pin" | silent | Nothing says what the send register holds after an `out`. The model shifts it one place (`lsb`: down, `msb`: up) and a 0 comes in at the other end. This shows in `mov x, osr` and when more bits are sent than were loaded | "After `out`, the send register shifts one place and a 0 enters at the other end." |
| G-05 | Section 4: "Read the pin into the receive register" | silent | Nothing says at which end the bit enters. The model: `lsb` enters at bit 7 and the register moves down; `msb` enters at bit 0 and the register moves up. This is the only way 8 reads give the byte the right way round | "`in ..., lsb` puts the bit in bit 7 and shifts down; `msb` puts it in bit 0 and shifts up." |
| G-06 | Section 11, ctl 4: "Counts down the bits to send like `out`" | silent | What the count does at 0 is not written (a v0 program can run `out` with nothing loaded). The model keeps it at 0. The other reading is that it wraps to 15 | "The bits-to-send count stops at 0." |
| G-07 | Section 11: "`out ..., rep` ... Repeats until OSR is empty (`ocnt` = 0)" | unclear | If the count is already 0 when the instruction is first tried: does one bit go out, or none? unspec in that state | "With nothing left to send, `out ..., rep` sends one bit." (or "... sends nothing and takes one tick.") |
| G-08 | Section 11: "Repeats until OSR is empty", "Repeats until a byte is complete" | silent | Nothing says how long each repeat takes. The model: each repeat is the whole instruction again, 1 tick plus the delay, also after the last bit | "Each repeat takes 1 tick plus the delay." |
| G-09 | Section 11: "Gives up after N ticks (1-32, or 1-16 with side-set); b = 1 if the level came" | unclear | Three things are not written. (1) Tick counting: the model tries on ticks 1 to N and gives up on tick N, so the instruction never takes more than N ticks. (2) b when it gives up: the model sets b = 0. (3) Delay after it: the delay field holds N - 1, so the model uses no delay | "The pin is tested on each of the N ticks. If it never matches, b = 0 and the next instruction is tried on tick N + 1. A timed wait has no delay." |
| G-10 | Section 4: "Stall until the pin reads that level"; section 11, ctl 12: "b = 1 if ISR equals y" | silent | A plain `wait` leaves b alone in the model. `cmp` gives b = 0 when they differ | "A plain `wait` does not change b." and "`cmp` sets b = 0 when they differ." |
| G-11 | Section 11: "Repeats until a byte is complete"; ctl 3: "into `isr` it leaves the bit count alone" | silent | The receive bit count is never defined. The model: every `in` (with or without `rep`) adds 1, it wraps from 7 to 0, and a byte is complete when it wraps. So `in ..., rep` started in the middle of a byte reads fewer than 8 bits. What `push` does to the count is G-38. `push b` (ctl 9) leaves the count alone in the model | "Every `in` adds 1 to the bit count, which wraps at 8." and a list of what resets it |
| G-12 | Section 11, parity row: "cleared by `pull`, `push` and `mov b, par`" | unclear | Are `pull x`, `pull y` and `push b` meant too? The model: `pull x` and `pull y` clear it (they are the `pull` instruction); `push b` does not (it is a ctl). `mov osr, ...` does not clear it | "Also cleared by `pull x` and `pull y`; not by `push b`." |
| G-13 | Section 11, ctl 9: "Pushes 0 or 1 (a status) to the host" | silent | The model pushes a byte of value 0 or 1 (b in bit 0, the other 7 bits 0) and leaves the receive register as it is | "`push b` hands the host the byte 0 or 1 and changes nothing else." |
| G-25 | Section 11, ctl 8 and 11: "keeps the next address; one level only", "Jumps to the address `call` kept" | silent | The model: the next address is `pc` + 1 and wraps from 63 to 0; a second `call` overwrites the kept address; `ret` does not change it; `ret` before any `call` jumps to whatever is kept | "A second `call` replaces the kept address. `ret` leaves it." |
| G-31 | Section 11: "`pull x`, `pull y` ... Loads a counter (8 bits) from the host" | silent | The model: they stall like `pull` when the host has no byte, they take the byte from the host, and they leave the send register and its bit count alone | "`pull x` and `pull y` stall like `pull` and do not touch the send register." |
| G-33 | Section 11: "Instruction 7 ... No delay." | silent | The model: every ctl takes exactly 1 tick. The document does not say what the assembler does with `[n]` on a ctl line or on a timed wait | "A ctl takes 1 tick. `[n]` on a ctl or a timed wait is an assembler error." |
| G-32 | Section 11, ctl 3: "`pins` (all 8 inputs at once, source only)" | unclear | The model copies the 8 pins as the engine sees them on that tick (after pin cleaning), in pin order: pin 0 in bit 0 | "`pins` is the 8 cleaned inputs, pin 0 in bit 0." |

## Pins and side-set

| Id | Where, and the sentence | Kind | Model | Closes it |
| --- | --- | --- | --- | --- |
| G-14 | Section 4: "let go"; "a 1 lets go"; section 11: "`side 1` lets go" | silent | Nothing says what the stored level of a pin becomes when it is let go. The model keeps the old stored level (`set pin, z`, `out ..., od` with a 1, open-drain `side 1`). This cannot be seen on the pin, only in the register. The checker no longer compares the stored level of a let-go pin, so this choice is not tested | "Letting go changes only the drive switch; the stored level stays." (or "The stored level of a let-go pin is not defined.") |
| G-15 | Section 4: "Put the next bit of the send register on the pin" | silent | Nothing says `out` switches the pin to drive. The model: plain `out` always drives the pin; `od` with a 0 drives it low | "`out` drives the pin (the drive switch goes on)." |
| G-17 | Section 11: "pin+1" (`pair` and `both`) | silent | Pin 7 has no pin+1. unspec for `pair` or `both` on pin 7 | "`pair` and `both` are not allowed on pin 7." (or "pin 7 + 1 is pin 0.") |
| G-18 | Section 2: "Nothing changes during a stall." Section 11: "Every instruction also sets that pin, in the same tick, also while it stalls" | contradiction | Section 11 wins: the side-set pin is written on every tick an instruction is tried, also on a stall and on a repeat. On a delay tick the model writes nothing (the pin already has the level) | "During a stall only the side-set pin can change. During a delay nothing changes." |
| G-19 | Section 11: "With `od`, `side 1` lets go"; "it wins over the instruction's own write" | silent | (1) Open-drain `side 0`: the model drives the pin low. (2) When the instruction writes the side-set pin and open-drain `side 1` lets it go: the model lets the pin go and keeps the level the instruction stored. Not visible on the pin | "With `od`, `side 0` drives low." |
| G-20 | Section 11: "bit 12 is the side-set value" | silent | With side-set off: for a ctl, the model ignores bit 12. For the other instructions bit 12 is the top delay bit (section 3) | "With side-set off, bit 12 of a ctl is ignored." |
| G-34 | Section 11: "The assembler puts the set-up instruction (ctl 10) in slot 0" | silent | Not said: whether the ctl 10's own bit 12 already sets the pin on that tick, whether side-set can be turned off or changed later, and that every label moves up by one and the program has 63 slots left. The model has nothing here (see G-01) | "Ctl 10 takes effect from the next instruction." and "With `.side`, the program starts at address 1." |

## Taken from the implementations, not from the document

These came from counterexamples: a state and a word where the model and the Verilog engine differed. In each, no sentence in `docs/isa.md` decides the case, and the Verilog and the simulator agree with each other. The rows stay open until the document says so. Until then, a mistake shared by the Verilog and the simulator in these cases would not be seen.

| Id | Where, and the sentence | Kind | Model | Closes it |
| --- | --- | --- | --- | --- |
| G-38 | Section 4: "`push` ... Give the receive register to the host, then clear it" | silent | Counterexample A: `push` (for example `0xC001`) with the receive bit count not 0. The sentence names the receive register, not the bit count. The model first left the count alone. The Verilog and the simulator set it to 0. **The model now does the same** (adopted). An assembled program can hold this word, so it stays checked | "`push` also sets the receive bit count to 0." |
| G-16 | Section 11: "`out pin, dir, pair` ... Also drives pin+1 with the opposite level"; section 4: "`out pin, msb, od` ... a 0 pulls the line low and a 1 lets go" | unclear | Counterexample B: `out` with `od` and `pair` together (for example `0x6C30`). The document shows the two flags only apart. Read word by word, the `pair` sentence would drive pin+1 with the opposite level; the Verilog and the simulator ignore `pair` and leave pin+1 alone. The assembler refuses the line, so no program holds this word. **The model raises unspec** (not adopted, not checked) | "`pair` and `od` cannot be used together; the assembler refuses the line. If the word is loaded anyway, `pair` is ignored." |

## Stale sentences

| Id | Where, and the sentence | Kind | Model | Closes it |
| --- | --- | --- | --- | --- |
| G-26 | Section 11, ctl 3: "On this branch, simulator only: the Verilog is in pull request #3 (Y-21)". Section 11, "Room left": "Ctl 4, 5, 8, 11, 12, `mov` source 5 and `in ..., inv` ... None of them has a meaning in the Verilog, and the random-program test leaves them out". Section 8: "`spi_to_uart` is skipped until the Verilog has `mov`" | stale | The model treats all of these as part of the instruction set, as the tables describe them | Remove the sentences, or say which engine has what today |
| G-27 | Section 2: "delay is 0 to 31". Section 3: "bits 12-8 delay". Section 4: "7 (not used in v0) v0 stops the engine". Section 5: "There is no timeout." Section 1 table. Section 10 as a whole | stale | Section 11 wins: delay is 0 to 15 with side-set, a ctl has no delay, instruction 7 is ctl, the timed wait is a timeout. The table in section 1 does not list the parity bit, the two bit counts, the kept `call` address or the side-set settings | Bring sections 1 to 5 up to date, or mark each such line "v0 only" |
| G-36 | Section 3: "bit 3 is always the 'which way' bit" | unclear | Bit 3 is the level in `wait`, part of the mode in `set`, the bit order in `out` and `in`. The model uses the tables in section 4, not this sentence | Drop the sentence, or list what bit 3 means per instruction |

## The written (assembly) form

| Id | Where, and the sentence | Kind | Model | Closes it |
| --- | --- | --- | --- | --- |
| G-28 | Section 4: "`jmp label`" | silent | The document never shows how a label is defined. `spec_encodings.json` assumes `name:` on a line of its own, and says so in each such example. Also not shown: comments, numbers in hex, a pin given as a number, whether `.div` may be left out, whether the output is padded to 64 words. The examples avoid all of these | A short "How a program is written" list: label, comment, numbers, settings |
| G-29 | Section 11: "`.side pin N [od]`, then `side 0`/`side 1` on every line" | unclear | Not clear whether `pin` is the word "pin" or a pin name, and where `side 0` goes on a line (before or after `[n]`). No side-set examples in `spec_encodings.json` (also because of G-01) | One full example line, for example "`set tx, 0 side 1 [3]`", with its word |
| G-37 | Section 11: "`out ..., rep`", "`in ..., rep`" | unclear | The order of several flags on one line is not given. One example assumes `rep` comes last (`out sda, msb, od, rep`) | "Flags may come in any order." (or the fixed order) |

## Things the checker's interface has that the document does not

| Id | Where, and the sentence | Kind | Model | Closes it |
| --- | --- | --- | --- | --- |
| G-30 | Section 11: "Gives up after N ticks" | silent | The document has no counter for the timed wait. The model uses the interface's `wc`: 0 at the first try, plus 1 on every failed try, back to 0 when the wait ends. A state where `wc` is not 0 outside a timed wait, or is above N - 1, cannot be reached; the model raises unspec there | Add the counter to the table in section 1 |
| G-35 | Section 4: "`pull` ... Stalls if there is none"; section 6: "The host must grab a received byte on the same clock edge the engine hands it over" | silent | The model: `pull` takes the byte on the tick it succeeds (`tx_pop` = 1 only then); `push` and `push b` hand over on their one tick (`rx_push` = 1 only then). Both strobes are 0 on stalls, delay ticks and between ticks | "The engine takes a host byte on the tick `pull` succeeds, and hands one over on the tick `push` runs." |
