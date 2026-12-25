// isa_spec.v: what docs/isa.md says one engine step must do.
//
// Written by the independent spec reader from docs/isa.md ONLY
// ("# Stage 1: the engine we are building", 300 lines).
// The writer has never seen src/, tools/, test/ or firmware/.
//
// One combinational module. Given the state now, the instruction word at pc
// and the inputs now, it gives the state after this clock edge.
//
// Every rule has a number (R-01 ...) and the section of docs/isa.md it comes
// from. Every place where the document does not decide is listed in
// verification/formal/spec_gaps.md (G-01 ...) and named next to the rule.
//
// Plain Verilog-2005. No clock, no memory, no initial, no latches.

`default_nettype none

module isa_spec (
    input  wire        tick,      // 1: this clock edge is an engine tick. 0: nothing may change
    input  wire [15:0] word,      // the instruction stored at address pc
    input  wire [7:0]  pin_in,    // the 8 pins as the engine sees them at this tick
    input  wire        tx_valid,  // the host has a byte waiting for pull
    input  wire [7:0]  tx_data,   // that byte
    // state now
    input  wire [5:0]  pc,        // address of the instruction to try next
    input  wire [5:0]  rpc,       // the address `call` kept
    input  wire [4:0]  dly,       // delay ticks still to hold before the next instruction is tried
    input  wire [4:0]  wc,        // ticks the current timed wait has already waited without success
    input  wire [7:0]  x, y,      // the counters
    input  wire [7:0]  osr, isr,  // send register, receive register
    input  wire [3:0]  ocnt,      // bits left to send
    input  wire [2:0]  icnt,      // bits received so far in the current byte (wraps at 8)
    input  wire        b,         // the last bit read
    input  wire        par,       // the parity bit
    input  wire        sen,       // side-set is on
    input  wire        sod,       // side-set is open drain
    input  wire [2:0]  spin,      // the side-set pin
    input  wire [7:0]  pin_out,   // the level stored for each pin
    input  wire [7:0]  pin_oe,    // 1: the pin is driven, 0: let go
    // state after this clock edge
    output reg  [5:0]  n_pc, n_rpc,
    output reg  [4:0]  n_dly, n_wc,
    output reg  [7:0]  n_x, n_y, n_osr, n_isr,
    output reg  [3:0]  n_ocnt,
    output reg  [2:0]  n_icnt,
    output reg         n_b, n_par, n_sen, n_sod,
    output reg  [2:0]  n_spin,
    output reg  [7:0]  n_pin_out, n_pin_oe,
    // to the host, during this clock
    output reg         tx_pop,    // the engine takes tx_data on this edge
    output reg         rx_push,   // the engine hands rx_data to the host on this edge
    output reg  [7:0]  rx_data,   // only looked at when rx_push is 1
    // 1: the document does not define what happens for this word in this state.
    // The checker skips this step. Use it for reserved encodings and for true gaps only.
    output reg         unspec
);

    // ------------------------------------------------------------------
    // The fields of the word (section 3, section 11)
    // ------------------------------------------------------------------

    // Section 3: bits 15-13 say which instruction.
    wire [2:0] op = word[15:13];

    // Section 3: "the pin number is always bits 2-0".
    wire [2:0] pin  = word[2:0];
    // Section 11: `pair` and `both` also touch "pin+1".
    // Pin 7 + 1 is not defined by the document (G-17); the model wraps to 0
    // and raises unspec.
    wire [2:0] pin1 = word[2:0] + 3'd1;

    wire [7:0] m_pin  = 8'd1 << pin;    // one-hot: the instruction's pin
    wire [7:0] m_pin1 = 8'd1 << pin1;   // one-hot: pin+1
    wire [7:0] m_side = 8'd1 << spin;   // one-hot: the side-set pin

    // R-04. Section 3: the delay is bits 12-8 (0 to 31).
    // Section 11, `.side` row: with side-set on, bit 12 is the side value
    // and "delays become 0-15", so the delay is bits 11-8.
    wire [4:0] dfield = sen ? {1'b0, word[11:8]} : word[12:8];

    // Section 11: with side-set, bit 12 of every word is the side value.
    wire       sbit = word[12];

    // R-03. Section 2: "Every instruction takes 1 tick plus its delay."
    // An instruction that finishes loads the delay counter with its delay
    // and moves to the next address.
    // Section 5: "The program counter wraps from 63 to 0." (6-bit add)
    wire [5:0] pc1 = pc + 6'd1;

    // This tick tries the instruction in `word` (interface: tick = 1, dly = 0).
    wire tried = tick && (dly == 5'd0);

    // The level of the instruction's pin, as the engine sees it now.
    wire pin_lvl = pin_in[pin];

    // ------------------------------------------------------------------
    // `out` and `out b`: the next bit of the send register
    // ------------------------------------------------------------------

    // R-16. Section 4: "Put the next bit of the send register on the pin".
    // `lsb` is lowest bit first, `msb` is highest bit first. Bit 3 = 1 is msb
    // (the same bit for `out` and for ctl 4, `out b`).
    // The document does not say what the register holds afterwards (G-04).
    // Model: it shifts one place away from the end the bit left, 0 comes in.
    wire       obit   = word[3] ? osr[7] : osr[0];
    wire [7:0] osr_sh = word[3] ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};

    // R-20. Section 11: `out` and `out b` count down the bits to send.
    // At 0 the document does not say (G-06). Model: it stays at 0.
    wire [3:0] ocnt_dn = (ocnt == 4'd0) ? 4'd0 : (ocnt - 4'd1);

    // R-17, R-18. The `out` pin write.
    // Plain: the pin is driven with the bit.
    // `od` (bit 4): "a 0 pulls the line low and a 1 lets go".
    // A let-go pin keeps its stored level (interface note, G-14).
    wire [7:0] out_po0 = word[4] ? (obit ? pin_out            : (pin_out & ~m_pin))
                                 : (obit ? (pin_out | m_pin)  : (pin_out & ~m_pin));
    wire [7:0] out_pe0 = word[4] ? (obit ? (pin_oe & ~m_pin)  : (pin_oe | m_pin))
                                 : (pin_oe | m_pin);
    // R-19. Section 11, `pair` (bit 5): "Also drives pin+1 with the opposite
    // level". With `od` as well, the step is unspec (G-16); the value here
    // is then the literal reading and is not checked.
    wire [7:0] out_po = word[5] ? (obit ? (out_po0 & ~m_pin1) : (out_po0 | m_pin1)) : out_po0;
    wire [7:0] out_pe = word[5] ? (out_pe0 | m_pin1) : out_pe0;

    // ------------------------------------------------------------------
    // `in`: the bit read and the receive register
    // ------------------------------------------------------------------

    // R-23. Section 11, `inv` (bit 4): "Shifts in (and copies to b) the
    // opposite of the pin".
    wire       ibit = pin_lvl ^ word[4];

    // R-22. Section 4: "Read the pin into the receive register".
    // The document does not say which end the bit enters (G-05).
    // Model: lowest bit first means the first bit must end at bit 0 after
    // 8 reads, so it enters at bit 7 and the register moves down. Highest
    // bit first: it enters at bit 0 and the register moves up.
    wire [7:0] isr_sh = word[3] ? {isr[6:0], ibit} : {ibit, isr[7:1]};

    // R-24. Interface: icnt is the bits received so far, and wraps at 8.
    wire [2:0] icnt_up = icnt + 3'd1;

    // ------------------------------------------------------------------
    // `set`: the pin write
    // ------------------------------------------------------------------

    // R-15. Section 11, `both` (bit 5): "Also sets pin+1 the same way, in
    // the same tick".
    wire [7:0] m_set = word[5] ? (m_pin | m_pin1) : m_pin;

    // ------------------------------------------------------------------
    // `mov dst, src`: the value of the source
    // ------------------------------------------------------------------

    // R-34. Section 11, ctl 3: operand bits 6-4 are the source.
    // 0 osr, 1 x, 2 y, 3 isr, 4 pins (all 8 inputs at once), 5 zero.
    // Sources 6 and 7 are reserved ("Room left: ... mov sources 6-7").
    wire [7:0] mov_val = (word[6:4] == 3'd0) ? osr    :
                         (word[6:4] == 3'd1) ? x      :
                         (word[6:4] == 3'd2) ? y      :
                         (word[6:4] == 3'd3) ? isr    :
                         (word[6:4] == 3'd4) ? pin_in :
                                               8'h00;

    // ------------------------------------------------------------------
    // The timed wait
    // ------------------------------------------------------------------

    // R-13. Section 11: `wait lvl, pin, N` is `wait` bit 4, and "the delay
    // field holds N - 1". N is 1-32, or 1-16 with side-set, so the limit is
    // the same field as the delay (dfield).
    wire       timed_wait = (op == 3'd1) && word[4];
    wire [4:0] wlimit     = dfield;

    // R-48. Interface: "wc is 0 when an instruction is first tried".
    // So wc can only be other than 0 while a timed wait is being tried, and
    // then never above N - 1. Any other state cannot be reached, and the
    // document says nothing about it (G-30).
    wire wc_bad = (wc != 5'd0) && !(tried && timed_wait && (wc <= wlimit));

    // The pin state after the instruction's own write, before side-set.
    reg [7:0] a_pin_out, a_pin_oe;

    // ------------------------------------------------------------------
    // The instruction
    // ------------------------------------------------------------------
    always @* begin
        // Defaults: nothing changes, nothing goes to the host.
        n_pc      = pc;
        n_rpc     = rpc;
        n_dly     = dly;
        n_wc      = wc;
        n_x       = x;
        n_y       = y;
        n_osr     = osr;
        n_isr     = isr;
        n_ocnt    = ocnt;
        n_icnt    = icnt;
        n_b       = b;
        n_par     = par;
        n_sen     = sen;
        n_sod     = sod;
        n_spin    = spin;
        a_pin_out = pin_out;
        a_pin_oe  = pin_oe;
        tx_pop    = 1'b0;
        rx_push   = 1'b0;
        rx_data   = 8'h00;
        unspec    = 1'b0;

        if (!tick) begin
            // R-01. Section 2: "The engine does one thing per tick."
            // Between ticks nothing changes (interface note).
        end else if (dly != 5'd0) begin
            // R-02. Section 2: "Every instruction takes 1 tick plus its
            // delay." Section 5: "The delay starts after the instruction
            // finishes." A delay tick only counts the delay down.
            // Side-set does nothing on a delay tick: the pin already has
            // its level from the instruction's own tick (G-18).
            n_dly = dly - 5'd1;
            if (wc_bad) unspec = 1'b1;                       // R-48
        end else begin
            if (wc_bad) unspec = 1'b1;                       // R-48

            case (op)

            // ----------------------------------------------------------
            // 0: jmp. Section 4. Bits 7-6 condition, bits 5-0 address.
            // ----------------------------------------------------------
            3'd0: begin
                // R-09. Section 5: "A delay on jmp applies whether or not
                // it jumps."
                n_dly = dfield;
                n_pc  = pc1;                                 // R-03: not taken
                case (word[7:6])
                    // R-05. `jmp label`: always.
                    2'b00: n_pc = word[5:0];
                    // R-06. `jmp x--, label`: "If x is not 0: subtract 1
                    // and go to label." Section 5: "A counter only goes
                    // down when the jump is taken. It stops at 0."
                    2'b01: if (x != 8'd0) begin
                               n_x  = x - 8'd1;
                               n_pc = word[5:0];
                           end
                    // R-07. `jmp y--, label`: "Same for y--".
                    2'b10: if (y != 8'd0) begin
                               n_y  = y - 8'd1;
                               n_pc = word[5:0];
                           end
                    // R-08. `jmp b, label`: "Go to label if the last bit
                    // read was 1". Section 5: "jmp b only tests for 1."
                    default: if (b) n_pc = word[5:0];
                endcase
            end

            // ----------------------------------------------------------
            // 1: wait. Section 4. Bit 3 level, bits 2-0 pin.
            // Section 11: bit 4 makes it a timed wait.
            // ----------------------------------------------------------
            3'd1: begin
                // R-46. Bits 7-5 are not listed ("Room left: wait 3").
                if (word[7:5] != 3'd0) unspec = 1'b1;

                if (!word[4]) begin
                    // R-10. "Stall until the pin reads that level."
                    // Section 2: "Nothing changes during a stall."
                    // Section 5: "wait 1, scl [3] waits until the line is
                    // high, then holds 3 more ticks." and "wait looks for
                    // a level, not a change."
                    // `b` is not touched by a plain wait (G-10).
                    if (pin_lvl == word[3]) begin
                        n_pc  = pc1;
                        n_dly = dfield;
                    end
                end else begin
                    // Timed wait. Section 11: "Gives up after N ticks ...
                    // b = 1 if the level came". "A 1-tick limit reads a pin
                    // into b without shifting."
                    // The delay field is used for N - 1, so there is no
                    // delay after a timed wait (G-09).
                    if (pin_lvl == word[3]) begin
                        // R-11. The level came: b = 1, go on.
                        n_b   = 1'b1;
                        n_pc  = pc1;
                        n_wc  = 5'd0;
                        n_dly = 5'd0;
                    end else if (wc >= wlimit) begin
                        // R-12. This was tick N without the level: give up.
                        // b = 0 (implied by "b = 1 if the level came", G-09).
                        n_b   = 1'b0;
                        n_pc  = pc1;
                        n_wc  = 5'd0;
                        n_dly = 5'd0;
                    end else begin
                        // R-13. One more tick waited without success.
                        n_wc  = wc + 5'd1;
                    end
                end
            end

            // ----------------------------------------------------------
            // 2: set. Section 4. Bits 4-3 mode, bits 2-0 pin.
            // Section 11: bit 5 is `both`.
            // ----------------------------------------------------------
            3'd2: begin
                // R-46. Bits 7-6 are not listed ("Room left: set 2 and one
                // mode"). Mode 11 is the unused mode (G-22).
                if (word[7:6] != 2'd0)  unspec = 1'b1;
                if (word[4:3] == 2'b11) unspec = 1'b1;
                // R-47. `both` on pin 7: pin 8 does not exist (G-17).
                if (word[5] && (pin == 3'd7)) unspec = 1'b1;

                n_pc  = pc1;                                 // R-03
                n_dly = dfield;                              // R-03
                // R-14. "Drive low, drive high, or let go".
                // Let go keeps the stored level (interface note, G-14).
                case (word[4:3])
                    2'b00: begin
                        a_pin_out = pin_out & ~m_set;
                        a_pin_oe  = pin_oe  |  m_set;
                    end
                    2'b01: begin
                        a_pin_out = pin_out |  m_set;
                        a_pin_oe  = pin_oe  |  m_set;
                    end
                    2'b10: begin
                        a_pin_oe  = pin_oe  & ~m_set;
                    end
                    default: begin
                        // Unused mode: not defined. Nothing is written here.
                    end
                endcase
            end

            // ----------------------------------------------------------
            // 3: out. Section 4. Bit 4 od, bit 3 msb, bits 2-0 pin.
            // Section 11: bit 5 pair, bit 7 rep.
            // ----------------------------------------------------------
            3'd3: begin
                // R-46. Bit 6 is not listed ("Room left: out 1").
                if (word[6]) unspec = 1'b1;
                // R-47. `pair` on pin 7 (G-17).
                if (word[5] && (pin == 3'd7)) unspec = 1'b1;
                // `rep` tried with nothing left to send: the document does
                // not say whether a bit goes out (G-07).
                if (word[7] && (ocnt == 4'd0)) unspec = 1'b1;
                // `od` and `pair` together (G-16, counterexample B). The
                // document shows the two flags only apart, and never says
                // what pin+1 does when the first pin is open drain. The
                // assembler refuses the line, so no program holds this word.
                // Not defined: unspec. (The values below still follow the
                // words as written: pin+1 driven with the opposite level.
                // The Verilog and the simulator leave pin+1 alone instead.)
                if (word[4] && word[5]) unspec = 1'b1;

                n_osr     = osr_sh;                          // R-16
                n_ocnt    = ocnt_dn;                         // R-20
                // R-29. Section 11, parity row: "Flipped by every bit that
                // out, out b and in move". Model: par XOR the bit (G-03).
                n_par     = par ^ obit;
                a_pin_out = out_po;                          // R-17, R-18, R-19
                a_pin_oe  = out_pe;
                // R-21. Section 11, `rep` (bit 7): "Repeats until OSR is
                // empty (ocnt = 0)". Each repeat is the instruction again:
                // 1 tick plus the delay (G-08).
                n_dly     = dfield;
                if (word[7] && (ocnt_dn != 4'd0)) n_pc = pc;
                else                              n_pc = pc1;
            end

            // ----------------------------------------------------------
            // 4: in. Section 4. Bit 3 msb, bits 2-0 pin.
            // Section 11: bit 5 rep, bit 4 inv.
            // ----------------------------------------------------------
            3'd4: begin
                // R-46. Bits 7-6 are not listed ("Room left: in 2").
                if (word[7:6] != 2'd0) unspec = 1'b1;

                n_isr  = isr_sh;                             // R-22
                // R-22. "and copy it to b". With `inv`, the opposite (R-23).
                n_b    = ibit;
                n_par  = par ^ ibit;                         // R-29 (G-03)
                // R-24. Every `in` counts one received bit (G-11).
                // Only `push` sets the count back to 0 (G-38).
                n_icnt = icnt_up;
                // R-24. Section 11, `rep` (bit 5): "Repeats until a byte is
                // complete". Complete = the count wrapped to 0. Each repeat
                // is 1 tick plus the delay (G-08).
                n_dly  = dfield;
                if (word[5] && (icnt_up != 3'd0)) n_pc = pc;
                else                              n_pc = pc1;
            end

            // ----------------------------------------------------------
            // 5: ld. Section 4. Bit 7: 0 = x, 1 = y. Bits 6-0 value.
            // ----------------------------------------------------------
            3'd5: begin
                // R-25. "Load a counter with a number from 0 to 127".
                n_pc  = pc1;
                n_dly = dfield;
                if (word[7]) n_y = {1'b0, word[6:0]};
                else         n_x = {1'b0, word[6:0]};
            end

            // ----------------------------------------------------------
            // 6: pull / push. Section 4. Bit 0: 0 = pull, 1 = push.
            // Section 11: `pull` bits 2-1 pick x or y.
            // ----------------------------------------------------------
            3'd6: begin
                // R-46. Bits 7-3 are not listed ("Room left: pull/push 5").
                if (word[7:3] != 5'd0) unspec = 1'b1;

                if (word[0]) begin
                    // R-28. `push`: "Give the receive register to the host,
                    // then clear it". Section 5: "push never waits."
                    // Bits 2-1 belong to `pull` only.
                    if (word[2:1] != 2'd0) unspec = 1'b1;
                    rx_push = 1'b1;
                    rx_data = isr;
                    n_isr   = 8'h00;
                    // TAKEN FROM THE IMPLEMENTATIONS, NOT FROM THE DOCUMENT
                    // (G-38, counterexample A). The document does not say
                    // what `push` does to the bit count. The Verilog and the
                    // simulator both set it to 0, so the model does too.
                    // This stays an open gap until docs/isa.md says so.
                    n_icnt  = 3'd0;
                    n_par   = 1'b0;                          // R-30
                    n_pc    = pc1;
                    n_dly   = dfield;
                end else begin
                    // Which value of bits 2-1 means x and which y is not
                    // written down (G-02). Model: 01 = x, 10 = y, the same
                    // numbers `mov` uses for its registers. 11 has no meaning.
                    if (word[2:1] == 2'b11) unspec = 1'b1;
                    // R-26. `pull`: "Take the next byte from the host into
                    // the send register. Stalls if there is none".
                    // Section 2: "Nothing changes during a stall."
                    if (tx_valid) begin
                        tx_pop = 1'b1;
                        // R-30. Parity: "cleared by pull, push and
                        // mov b, par". `pull x` and `pull y` are read as
                        // pulls too (G-12).
                        n_par  = 1'b0;
                        n_pc   = pc1;
                        n_dly  = dfield;
                        case (word[2:1])
                            2'b00: begin
                                // Section 5: "pull overwrites."
                                // Section 11: "pull and mov osr set 8 bits".
                                n_osr  = tx_data;
                                n_ocnt = 4'd8;
                            end
                            // R-27. `pull x`, `pull y`: "Loads a counter
                            // (8 bits) from the host".
                            2'b01: n_x = tx_data;
                            2'b10: n_y = tx_data;
                            default: begin
                                // No meaning: not defined.
                            end
                        endcase
                    end
                end
            end

            // ----------------------------------------------------------
            // 7: ctl. Section 11. "Bits 11-8 pick the sub-operation, bits
            // 7-0 are its operand, bit 12 is the side-set value. No delay."
            // ----------------------------------------------------------
            default: begin
                // R-31. No delay: the next instruction is tried next tick.
                // With side-set off, bit 12 has nothing to set and is
                // ignored (G-20).
                n_pc  = pc1;
                n_dly = 5'd0;
                case (word[11:8])
                    // R-32. `mov osr, n`: "OSR = n, 8 bits to send".
                    4'd0: begin
                        n_osr  = word[7:0];
                        n_ocnt = 4'd8;
                    end
                    // R-33. `mov x, n` / `mov y, n`: "Load a counter with
                    // 0-255".
                    4'd1: n_x = word[7:0];
                    4'd2: n_y = word[7:0];
                    // R-34. `mov dst, src`: "Copies a register into another;
                    // the source is left as it is." Bits 6-4 source, bits
                    // 1-0 destination, "bits 7, 3, 2 are 0".
                    // "Into osr it also sets 8 bits to send, like pull;
                    // into isr it leaves the bit count alone."
                    4'd3: begin
                        if (word[7] || word[3] || word[2]) unspec = 1'b1;  // R-46
                        if (word[6:4] > 3'd5)              unspec = 1'b1;  // R-46
                        case (word[1:0])
                            2'd0: begin
                                n_osr  = mov_val;
                                n_ocnt = 4'd8;
                            end
                            2'd1: n_x   = mov_val;
                            2'd2: n_y   = mov_val;
                            default: n_isr = mov_val;
                        endcase
                    end
                    // R-35. `out b`: "Shifts the next OSR bit into b; no
                    // pin. Operand bit 3 = msb. Counts down the bits to send
                    // like out". Parity flips as for `out` (R-29).
                    4'd4: begin
                        if ((word[7:4] != 4'd0) || (word[2:0] != 3'd0)) unspec = 1'b1;  // R-46
                        n_b    = obit;
                        n_osr  = osr_sh;
                        n_ocnt = ocnt_dn;
                        n_par  = par ^ obit;
                    end
                    // R-36. `mov b, par`: "b = the parity bit, then clears
                    // it".
                    4'd5: begin
                        if (word[7:0] != 8'd0) unspec = 1'b1;              // R-46
                        n_b   = par;
                        n_par = 1'b0;
                    end
                    // R-37. `bits n`: "Send only n bits from OSR (with
                    // rep)". The count has 4 bits; n above 15 does not fit
                    // (G-24).
                    4'd7: begin
                        if (word[7:4] != 4'd0) unspec = 1'b1;
                        n_ocnt = word[3:0];
                    end
                    // R-38. `call label`: "Jumps to the operand's address
                    // (bits 5-0) and keeps the next address; one level only".
                    4'd8: begin
                        if (word[7:6] != 2'd0) unspec = 1'b1;              // R-46
                        n_pc  = word[5:0];
                        n_rpc = pc1;
                    end
                    // R-39. `push b`: "Pushes 0 or 1 (a status) to the
                    // host". The receive register and the parity bit are
                    // not touched (G-12, G-13).
                    4'd9: begin
                        if (word[7:0] != 8'd0) unspec = 1'b1;              // R-46
                        rx_push = 1'b1;
                        rx_data = {7'd0, b};
                    end
                    // R-40. ctl 10: "Side-set: on, pin, open drain".
                    // The document does not say which operand bits hold
                    // these three things (G-01). Not defined; the model
                    // leaves sen, sod and spin as they are and raises unspec.
                    4'd10: begin
                        unspec = 1'b1;
                    end
                    // R-41. `ret`: "Jumps to the address call kept".
                    4'd11: begin
                        if (word[7:0] != 8'd0) unspec = 1'b1;              // R-46
                        n_pc = rpc;
                    end
                    // R-42. `cmp isr, y`: "b = 1 if ISR equals y" (and 0 if
                    // it does not).
                    4'd12: begin
                        if (word[7:0] != 8'd0) unspec = 1'b1;              // R-46
                        n_b = (isr == y);
                    end
                    // R-43. Sub-operations 6 and 13-15: "Reserved. The
                    // Verilog gives them no meaning (they run as a step that
                    // does nothing); the simulator stops on them. Do not
                    // use". Two behaviours are named, so not defined (G-23).
                    default: begin
                        unspec = 1'b1;
                    end
                endcase
            end

            endcase
        end
    end

    // ------------------------------------------------------------------
    // Side-set (section 11, `.side` row)
    // ------------------------------------------------------------------
    // R-44. "Every instruction also sets that pin, in the same tick, also
    // while it stalls; it wins over the instruction's own write."
    // So it applies on every tick an instruction is tried (also a stall or
    // a repeat), and it is applied last.
    // R-45. "With od, side 1 lets go." Side 0 with od drives low (G-19).
    // A let-go pin keeps its stored level (interface note, G-14).
    always @* begin
        n_pin_out = a_pin_out;
        n_pin_oe  = a_pin_oe;
        if (tried && sen) begin
            if (!sod) begin
                n_pin_out = sbit ? (a_pin_out | m_side) : (a_pin_out & ~m_side);
                n_pin_oe  = a_pin_oe | m_side;
            end else if (sbit) begin
                n_pin_oe  = a_pin_oe & ~m_side;
            end else begin
                n_pin_out = a_pin_out & ~m_side;
                n_pin_oe  = a_pin_oe | m_side;
            end
        end
    end

endmodule

`default_nettype wire
