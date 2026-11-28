// =====================================================================================
// TE-16 engine, instruction set v1
// =====================================================================================
//
// WHAT THIS IS
//   A very small processor whose only job is to wiggle and read pins with exact timing, so
//   that one chip can speak UART, SPI, I2C, USB low speed and Ethernet 10BASE-T from a
//   program the host loads. The instruction set is in docs/isa.md (sections 1-7 are v0,
//   section 11 is what v1 adds). ref-only-learning/engine-explained.md explains it from
//   first principles; Part 9 there walks through every program and the lines of this file
//   it depends on.
//
// HOW TIME WORKS
//   The chip clock is 60 MHz. The engine does NOT act on every clock: a counter (the
//   "divider") makes a one-clock pulse called a TICK once every `div` clocks, and the
//   engine only changes anything on a tick. Every instruction takes 1 tick, plus its
//   delay (0-31 extra ticks), plus any ticks it spends STALLED (waiting for a pin, for a
//   byte from the host, or for the bit clock).
//
// ONE INSTRUCTION = 16 BITS
//      15 14 13 | 12 11 10  9  8 | 7  6  5  4  3  2  1  0
//      op       | delay          | arg (meaning depends on op)
//   op     which of the 8 instructions (see OP_* below)
//   delay  extra ticks after the instruction. Two exceptions:
//            - with side-set on, bit 12 is the side-set pin's value and the delay is bits 11-8
//              (0-15);
//            - for op 7 (ctl), bits 11-8 pick the sub-operation, and there is no delay.
//   arg    pin numbers, levels, jump addresses, option bits. Each op's section below draws
//          its own bit map.
//
// HOW THIS FILE IS BUILT (read this before the code)
//   A clocked design is "registers + logic between them". This file keeps the two apart:
//
//     1. registers  (`reg x;` stored in flip-flops)          section "REGISTERS"
//     2. next-state logic, one big `always @*` block          section "NEXT STATE"
//        For every register `x` there is a matching `n_x`, "the value x will have after this
//        clock edge". The block starts with n_x = x for every register (so anything not
//        mentioned keeps its value), then overwrites only what this tick changes.
//     3. one clocked block that copies every n_x into x       section "STORE"
//
//   The next-state block runs in a fixed order, and the order matters, because later steps
//   see what earlier steps wrote (in `always @*`, `=` takes effect immediately, like normal
//   code):
//       step 1  every tick: run the bit clock, Manchester mid-bit change
//       step 2  if a delay is counting down, count it and stop there
//       step 3  if the bit clock is not due yet, stall
//       step 4  otherwise do the instruction (the big `case (op)`)
//       step 5  CRC unit: take in one bit if step 4 asked for it
//       step 6  side-set: force the side pin (wins over step 4's pin writes)
//       step 7  finished? load the next delay and move the program counter
//
//   tools/engine.js does exactly the same steps in the same order in JavaScript.
//   test/engine/lockstep.js runs both on the same programs and compares every register on
//   every tick, so if you change behaviour here you must change engine.js the same way.
//
// VERILOG REMINDERS
//   `always @*`              pure logic: nothing is stored, it just computes n_* values.
//   `always @(posedge clk)`  storage: happens once per clock edge; `<=` assigns.
//   `8'd5`                   the number 5, 8 bits wide.  `{a, b}` glues bits together.
//   `x[3:0]`                 bits 3 down to 0 of x.      `c ? p : q` is "if c then p else q".
// =====================================================================================
`default_nettype none

module te16_core (
    input  wire        clk,
    input  wire        rst_n,      // synchronous reset, active low. Clears every register except
                                   //   program memory (the host must reload all 64 slots anyway)
    input  wire [15:0] div,        // one tick every `div` clocks (0 behaves like 1)
    input  wire        run,        // 1 = run; 0 = hold still (no ticks) so the host can load

    input  wire        prog_we,    // program loading: on a clock with prog_we = 1,
    input  wire [5:0]  prog_addr,  //   slot prog_addr (0-63) gets
    input  wire [15:0] prog_data,  //   this instruction word

    input  wire [7:0]  pin_in,     // pin levels, already cleaned by pin_sync.v (2 clocks late)
    output reg  [7:0]  pin_out,    // level each pin would drive...
    output reg  [7:0]  pin_oe,     // ...if this bit is 1. 0 = let go (input, or open drain "1")

    // Host to engine: one byte waits in the host link until `pull` takes it.
    input  wire        tx_valid,   // the host has a byte waiting...
    input  wire [7:0]  tx_data,    // ...this one
    output reg         tx_pop,     // 1 for one clock when pull takes it

    // Engine to host: `push` hands over a byte. It never waits; if the host link is still
    // full, the link drops the byte (see src/project.v).
    output reg         rx_push,    // 1 for one clock when a byte goes to the host...
    output reg  [7:0]  rx_data     // ...this one
);
  // The 3-bit op field. (OP_FIFO is pull/push: the host link's byte queues.)
  localparam OP_JMP = 3'd0, OP_WAIT = 3'd1, OP_SET = 3'd2, OP_OUT = 3'd3,
             OP_IN  = 3'd4, OP_LD   = 3'd5, OP_FIFO = 3'd6, OP_CTL = 3'd7;

  // ===================================================================================
  // REGISTERS
  // All of them reset to 0 except `prev` (see below). Sizes are the smallest that work.
  // ===================================================================================

  // ---- the v0 engine: these seven are all a v0 program ever uses ----
  reg  [5:0]  pc;              // program counter: slot of the instruction to run (0-63)
  reg  [4:0]  dly;             // delay ticks still to wait before the next instruction
  reg  [7:0]  x, y;            // loop counters for `jmp x--` / `jmp y--`. 8 bits so that
                               //   `pull x` and `mov x, n` can load a whole byte (0-255)
  reg  [7:0]  osr;             // output shift register: the byte being sent, bit by bit
  reg  [7:0]  isr;             // input shift register: the byte being received
  reg         b;               // a 1-bit flag for `jmp b`: the last bit read, "did the byte
                               //   come", "did the wait succeed", "is the CRC right", ...

  // ---- timed waits (`wait lvl, pin, N`) ----
  reg  [4:0]  wc;              // ticks this wait has waited so far; gives up when it reaches N

  // ---- side-set: one pin that every instruction also sets, in the same tick ----
  reg         sen;             // side-set on
  reg         sod;             // side-set pin is open drain (1 = let go instead of drive high)
  reg  [2:0]  spin;            // which pin

  // ---- line coder and bit clock (USB and Ethernet) ----
  reg  [1:0]  mode;            // how `out`/`in` put bits on the wire:
                               //   0 = plain, 1 = NRZI (USB), 2 = Manchester (Ethernet),
                               //   3 = NRZI receive still skipping the SYNC at a packet's
                               //       start; it becomes 1 when the SYNC ends.
                               //   So mode[0] = 1 means NRZI (modes 1 and 3).
  reg  [4:0]  bp;              // bit clock period in ticks (0 = bit clock off)
  reg  [5:0]  pt;              // ticks until the next bit boundary; counts down every tick.
                               //   A paced `out`/`in` stalls until it reaches 0
  reg         lvl;             // the line's level: last level sent (NRZI out) or read (in).
                               //   NRZI sends a 0 as "change the level", a 1 as "keep it"
  reg  [2:0]  ones;            // 1s in a row. USB inserts a 0 after six 1s ("bit stuffing")
  reg  [1:0]  ep;              // `eop` (USB end of packet) is a short sequence; ep = which part

  // ---- Manchester: every bit is "opposite, then the bit", changing in the middle ----
  reg         mpend;           // the mid-bit change is still to come for the bit just sent...
  reg         mpair;           // ...on a pin pair (pin and pin+1, like Ethernet's TD+ / TD-)
  reg  [2:0]  mpin;            // ...on this pin

  // ---- bit counters for `rep` (one instruction moves a whole byte) ----
  reg  [3:0]  ocnt;            // bits still in osr to send (`pull` and `mov osr` set it to 8)
  reg  [2:0]  icnt;            // bits received into isr so far; a byte is done when it wraps to 0

  // ---- CRC unit (checksums computed on the chip) ----
  reg  [1:0]  crcm;            // which CRC: 0 off, 1 CRC-5/USB, 2 CRC-16/USB, 3 CRC-32 (Ethernet)
  reg  [31:0] crc;             // the CRC register (only the low 5 or 16 bits for the short ones)
  reg  [5:0]  crem;            // CRC bits not yet sent by `mov osr, crc`
  reg         fed;             // at least one bit has gone in since `crc ...` started it

  // ---- edge detection ----
  reg         prev;            // the level the last `in` saw on its pin, updated on every tick
                               //   an `in` is tried (stalled or run). A paced `in` that now sees
                               //   a different level knows an edge happened. Resets to 1 so an
                               //   idle-high line does not look like an edge at the start

  // ===================================================================================
  // PROGRAM MEMORY: 64 slots x 16 bits, in its own module (src/te16_imem.v)
  // The read has no clock delay: w is always the instruction at slot pc.
  // ===================================================================================
  wire [15:0] w;
  te16_imem u_imem (.clk(clk), .we(prog_we), .waddr(prog_addr), .wdata(prog_data), .raddr(pc), .rdata(w));

`ifdef __ICARUS__
  // Simulation only (Icarus Verilog): a copy named `mem`, because the testbench
  // test/testbenches/tb_control.v reads dut.mem[i] on both this engine and the reference.
  // Never built into the chip.
  wire [15:0] mem [0:63];
  genvar gi;
  generate for (gi = 0; gi < 64; gi = gi + 1) begin : g_mem
    assign mem[gi] = u_imem.mem[gi];
  end endgenerate
`endif

  // ===================================================================================
  // THE TICK (the divider)
  // divcnt counts clocks 0, 1, 2, ... When divcnt + 1 reaches div, this clock is a tick and
  // the count starts again from 0. So with div = 4: tick on every 4th clock.
  //   - ">=" instead of "==": if the host lowers div while running, the tick comes at once
  //     instead of after the counter wraps around (65,536 clocks).
  //   - div = 0 or 1: divnxt >= div is always true, so every clock is a tick.
  //   - 16 bits is enough: divcnt never passes div - 1, so divcnt + 1 never overflows.
  // ===================================================================================
  reg  [15:0] divcnt;
  wire [15:0] divnxt = divcnt + 16'd1;
  wire tick = run && divnxt >= div;
  always @(posedge clk)
    if (!rst_n || !run || tick) divcnt <= 16'd0;
    else                        divcnt <= divnxt;

  // ===================================================================================
  // DECODING: name the fields of the current instruction w. These are only wires (no
  // gates), except pin1, half1 and paced.
  // ===================================================================================
  wire [2:0] op    = w[15:13];
  wire [7:0] a     = w[7:0];                     // the arg field
  wire [2:0] pin   = a[2:0];                     // most instructions name a pin in bits 2-0
  wire [2:0] pin1  = pin + 3'd1;                 // the pair's other pin (7 wraps round to 0)
  wire [4:0] d     = sen ? {1'b0, w[11:8]}       // the delay: bits 11-8 with side-set on,
                         : w[12:8];              //   bits 12-8 otherwise
  wire       sv    = w[12];                      // the side-set value (when side-set is on)
  wire [3:0] sub   = w[11:8];                    // ctl's sub-operation
  wire       inbit = pin_in[pin];                // the named pin's level right now

  // Ticks from now to the middle of a bit: bp/2 - 1. (`bp[4:1]` is bp/2, rounded down.)
  // Used to sample half a bit after an edge, i.e. in the middle of the next bit.
  wire [5:0] half1 = (bp[4:1] == 4'd0) ? 6'd0 : {2'b0, bp[4:1]} - 6'd1;

  // "Paced": this is an out or in while the bit clock is on, so it must wait for pt = 0.
  wire       paced = bp != 5'd0 && (op == OP_OUT || op == OP_IN);

  // ===================================================================================
  // CRC CONSTANTS
  // USB and Ethernet send the lowest bit first, so the CRC register shifts RIGHT and every
  // polynomial is written bit-reversed ("reflected"). The parameters are RevEng's catalogue
  // entries (reveng.sourceforge.io/crc-catalogue). Each function takes the mode m:
  //   1 = CRC-5/USB, 2 = CRC-16/USB, 3 = CRC-32 (Ethernet). Mode 0 = off.
  // ===================================================================================

  // The polynomial, reflected: x^5+x^2+1 (0x05 -> 0x14), x^16+x^15+x^2+1 (0x8005 -> 0xA001),
  // and Ethernet's 0x04C11DB7 -> 0xEDB88320.
  function [31:0] crc_poly(input [1:0] m);
    crc_poly = m == 2'd1 ? 32'h0000_0014 : m == 2'd2 ? 32'h0000_A001 : 32'hEDB8_8320;
  endfunction

  // Start value: all ones, as wide as the CRC.
  function [31:0] crc_init(input [1:0] m);
    crc_init = m == 2'd0 ? 32'd0 : m == 2'd1 ? 32'h0000_001F : m == 2'd2 ? 32'h0000_FFFF : 32'hFFFF_FFFF;
  endfunction

  // What the register holds after a CORRECT message followed by its own (inverted) CRC.
  // This is how a receiver checks without knowing the CRC in advance: feed everything in,
  // compare with this constant. RevEng calls it the residue (0x0C, 0x800D, 0xC704DD7B);
  // these are the same values bit-reversed.
  function [31:0] crc_res(input [1:0] m);
    crc_res = m == 2'd0 ? 32'd0 : m == 2'd1 ? 32'h0000_0006 : m == 2'd2 ? 32'h0000_B001 : 32'hDEBB_20E3;
  endfunction

  // Width in bits: how many bits `mov osr, crc` has to send in total.
  function [5:0] crc_width(input [1:0] m);
    crc_width = m == 2'd0 ? 6'd0 : m == 2'd1 ? 6'd5 : m == 2'd2 ? 6'd16 : 6'd32;
  endfunction

  // ===================================================================================
  // NEXT STATE
  // ===================================================================================

  // n_<name> = the value <name> will have after this clock edge. One per register.
  // (n_out and n_oe are the next pin_out and pin_oe.)
  reg  [5:0]  n_pc, n_pt, n_crem;
  reg  [4:0]  n_dly, n_wc, n_bp;
  reg  [7:0]  n_x, n_y, n_osr, n_isr, n_out, n_oe;
  reg         n_b, n_sen, n_sod, n_lvl, n_mpend, n_mpair, n_fed, n_prev;
  reg  [2:0]  n_spin, n_ones, n_icnt, n_mpin;
  reg  [1:0]  n_mode, n_ep, n_crcm;
  reg  [3:0]  n_ocnt;
  reg  [31:0] n_crc;

  // Scratch values: worked out and used within one tick, never stored.
  reg         stall;           // the instruction cannot finish this tick; try again next tick
  reg         hold;            // it finished, but run it again (rep, an inserted bit): pc stays
  reg  [4:0]  post;            // the delay to load when it finishes (normally d; 0 for ctl
                               //   and timed waits, whose delay field means something else)
  reg  [5:0]  nxt;             // where pc goes when it finishes: pc + 1, or a jump address
  reg         take;            // jmp: the condition is true, so jump
  reg         timed;           // wait: this is a timed wait (gives up after N ticks)
  reg         want;            // wait: the level it waits for
  reg         bit_;            // out: the bit being sent
  reg         v;               // NRZI in: the decoded bit (1 = the line did not change)
  reg         se0;             // NRZI in: both USB lines low = end of packet
  reg         done;            // in: a whole byte is in (or the packet ended), so rep stops
  reg         crc_go;          // out/in: this bit also goes into the CRC unit (step 5)...
  reg         crc_in;          // ...and this is the bit
  reg  [3:0]  n8;              // mov osr, crc: how many CRC bits this byte carries (8 or fewer)
  reg  [7:0]  mmask;           // Manchester: the pin(s) to flip at mid-bit

  always @* begin
    // ---- step 0: by default nothing changes ----
    n_pc = pc; n_dly = dly; n_wc = wc; n_x = x; n_y = y; n_osr = osr; n_isr = isr; n_b = b;
    n_out = pin_out; n_oe = pin_oe;
    n_sen = sen; n_sod = sod; n_spin = spin;
    n_mode = mode; n_bp = bp; n_lvl = lvl; n_ones = ones; n_pt = pt; n_ep = ep;
    n_icnt = icnt; n_ocnt = ocnt;
    n_mpend = mpend; n_mpair = mpair; n_mpin = mpin;
    n_crcm = crcm; n_crc = crc; n_crem = crem; n_fed = fed;
    n_prev = prev;
    tx_pop = 1'b0; rx_push = 1'b0; rx_data = isr;  // no byte moves unless pull/push says so
    stall = 1'b0; hold = 1'b0; post = d; nxt = pc + 6'd1;
    take = 1'b0; timed = 1'b0; want = 1'b0; bit_ = 1'b0; v = 1'b0; se0 = 1'b0; done = 1'b0;
    crc_go = 1'b0; crc_in = 1'b0; n8 = 4'd0; mmask = 8'd0;

    // Nothing at all happens between ticks, or in reset.
    if (rst_n && tick) begin

      // ---- step 1: things that happen on every tick, whatever the instruction ----

      n_pt = pt != 6'd0 ? pt - 6'd1 : 6'd0;                 // the bit clock counts down to 0

      // Manchester: the bit sent by the last `out` started with the opposite level; half a
      // bit later (pt has counted down to bp/2) flip the pin(s) to the bit's own level. This
      // is the change in the middle of every bit that carries Ethernet's data.
      if (mpend && pt == {2'b0, bp[4:1]}) begin
        mmask = 8'd1 << mpin;
        if (mpair) mmask = mmask | (8'd1 << (mpin + 3'd1));
        n_out = n_out ^ mmask; n_mpend = 1'b0;
      end

      // ---- step 2: a delay is counting: count it and do nothing else ----
      if (dly != 5'd0) n_dly = dly - 5'd1;
      else begin

        if (op == OP_IN) n_prev = inbit;                    // remember what this `in` sees

        // ---- step 3: a paced out/in waits for the bit boundary ----
        if (paced && pt != 6'd0) begin
          stall = 1'b1;
          // A paced `in` that sees its pin change re-centres: the next sample is half a bit
          // after the edge. This keeps a receiver in step with a sender whose clock differs.
          if (op == OP_IN && inbit != prev) n_pt = half1;
        end else case (op)

          // ---- step 4: the instruction ----

          // ----------------------------------------------------------------------------
          // jmp  [7-6 condition | 5-0 address]
          //   condition: 0 always, 1 "x--" (jump if x != 0, then x - 1),
          //              2 "y--" (the same with y), 3 "b" (jump if b = 1).
          //   A counter only goes down when the jump is taken, so it stops at 0, and
          //   `ld x, 7` gives 8 passes round a loop.
          // ----------------------------------------------------------------------------
          OP_JMP: begin
            case (a[7:6])
              2'd0: take = 1'b1;
              2'd1: take = x != 8'd0;
              2'd2: take = y != 8'd0;
              default: take = b;
            endcase
            if (take) begin
              nxt = a[5:0];
              if (a[7:6] == 2'd1) n_x = x - 8'd1;
              if (a[7:6] == 2'd2) n_y = y - 8'd1;
            end
          end

          // ----------------------------------------------------------------------------
          // wait  [5 change | 4 timed | 3 level | 2-0 pin]
          //   Stall until the pin reads `level`.
          //   change (v1): wait for the opposite of the last level read or sent, whatever
          //     it was. With the bit clock on, the next sample is set half a bit later.
          //   timed (v1): give up after N ticks. The delay field holds N - 1, so there is
          //     no delay after a timed wait. b = 1 if the level came, 0 if it gave up.
          // ----------------------------------------------------------------------------
          OP_WAIT: begin
            timed = a[4];
            want  = a[5] ? ~lvl : a[3];
            if (timed) post = 5'd0;
            if (inbit == want) begin                        // the level is here: done
              if (timed) n_b = 1'b1;
              if (a[5] && bp != 5'd0) n_pt = half1;
            end else if (timed && wc >= d) n_b = 1'b0;     // waited N ticks: give up, done
            else begin                                      // keep waiting
              stall = 1'b1;
              if (timed) n_wc = wc + 5'd1;
            end
          end

          // ----------------------------------------------------------------------------
          // set  [5 both | 4-3 how | 2-0 pin]
          //   how: 0 drive low, 1 drive high, 2 let go (input, or open drain "1"),
          //        3 do nothing (free for later).
          //   both (v1): pin+1 gets the same, in the same tick (USB end of packet and
          //     Ethernet idle need both wires to change together).
          // ----------------------------------------------------------------------------
          OP_SET: if (a[4:3] != 2'd3) begin
            n_oe[pin] = !a[4];
            if (!a[4]) n_out[pin] = a[3];
            if (a[5]) begin n_oe[pin1] = !a[4]; if (!a[4]) n_out[pin1] = a[3]; end
          end

          // ----------------------------------------------------------------------------
          // out  [7 rep | 6 crc | 5 pair | 4 open drain | 3 highest bit first | 2-0 pin]
          //   Shift one bit out of osr onto the pin. Lowest bit first (UART, USB,
          //   Ethernet) or highest first (SPI, I2C).
          //   rep (v1): run again until osr is empty, so one instruction sends a byte.
          //   crc (v1): the bit also goes into the CRC unit.
          //   pair (v1): pin+1 gets the opposite level (USB D+/D-, Ethernet TD+/TD-).
          //   open drain: a 0 pulls the pin low, a 1 lets it go (I2C).
          //   How the bit becomes a level depends on the line coder (`mode`).
          // ----------------------------------------------------------------------------
          OP_OUT: begin
            if (mode[0] && ones == 3'd6) begin
              // NRZI after six 1s in a row: USB requires an inserted 0 (a change of level).
              // Send it now and use no data; `hold` runs this same out again next bit.
              n_lvl = ~lvl; n_out[pin] = ~lvl; n_oe[pin] = 1'b1;
              n_ones = 3'd0; hold = 1'b1;
            end else begin
              // take the next bit from osr and shift osr along
              bit_  = a[3] ? osr[7] : osr[0];
              n_osr = a[3] ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};
              if (ocnt != 4'd0) n_ocnt = ocnt - 4'd1;
              crc_go = a[6]; crc_in = bit_;

              if (mode[0]) begin
                // NRZI: a 0 changes the level, a 1 keeps it; count 1s for bit stuffing
                n_lvl  = bit_ ? lvl : ~lvl;
                n_ones = bit_ ? ones + 3'd1 : 3'd0;
                n_out[pin] = n_lvl; n_oe[pin] = 1'b1;
              end else if (mode == 2'd2) begin
                // Manchester: the first half of the bit is the opposite level; step 1 of a
                // later tick flips it to the bit's own level in the middle of the bit
                n_out[pin] = ~bit_; n_oe[pin] = 1'b1;
                n_mpend = 1'b1; n_mpin = pin; n_mpair = a[5];
              end else if (a[4]) begin
                // plain, open drain: 0 = pull low, 1 = let go
                n_out[pin] = 1'b0; n_oe[pin] = ~bit_;
              end else begin
                // plain: drive the bit
                n_out[pin] = bit_; n_oe[pin] = 1'b1;
              end

              hold = a[7] && n_ocnt != 4'd0;               // rep: again until osr is empty
            end

            // pair: pin+1 always shows the opposite of pin (not for plain open drain)
            if (a[5] && (mode != 2'd0 || !a[4])) begin
              n_out[pin1] = ~n_out[pin]; n_oe[pin1] = 1'b1;
            end

            // the bit clock starts timing the next bit from now
            if (paced) n_pt = {1'b0, bp} - 6'd1;
          end

          // ----------------------------------------------------------------------------
          // in  [5 rep | 4 crc | 3 highest bit first | 2-0 pin]
          //   Shift the pin's level into isr. b = the bit too (v1), so `jmp b` can test it.
          //   rep (v1): run again until a byte is complete.
          //   crc (v1): the bit also goes into the CRC unit.
          //   With NRZI on (USB) it decodes as it goes: see the branch below.
          // ----------------------------------------------------------------------------
          OP_IN: begin
            if (mode[0]) begin
              // NRZI receive (USB). Pin and pin+1 are D- and D+.
              se0 = !inbit && !pin_in[pin1];
              n_b = se0;
              if (se0) done = 1'b1;                         // both low: end of packet, stop
              else begin
                v = inbit == lvl;                           // no change = 1, change = 0
                if (mode == 2'd3) begin
                  // Still in the SYNC pattern (seven 0s then a 1). Skip bits until the 1;
                  // the packet's real bits start after it, in plain NRZI (mode 1).
                  if (v) n_mode = 2'd1;
                  n_ones = 3'd0;
                end
                else if (ones == 3'd6) n_ones = 3'd0;      // the inserted 0 after six 1s: drop it
                else begin
                  // a real data bit
                  n_isr  = a[3] ? {isr[6:0], v} : {v, isr[7:1]};
                  n_ones = v ? ones + 3'd1 : 3'd0;
                  crc_go = a[4]; crc_in = v;
                  n_icnt = icnt + 3'd1;
                  if (n_icnt == 3'd0) begin
                    // 8 bits: the byte goes straight to the host (no push needed, because a
                    // USB packet does not stop between bytes)
                    rx_push = 1'b1; rx_data = n_isr; n_isr = 8'd0; done = 1'b1;
                  end
                end
              end
              n_lvl = inbit;
            end else begin
              // plain receive (UART, SPI, I2C)
              n_isr = a[3] ? {isr[6:0], inbit} : {inbit, isr[7:1]};
              n_b = inbit; n_lvl = inbit;
              crc_go = a[4]; crc_in = inbit;
              n_icnt = icnt + 3'd1; done = n_icnt == 3'd0;
            end

            hold = a[5] && !done;                           // rep: again until a byte is complete

            // the bit clock starts timing the next bit from now
            if (paced) n_pt = {1'b0, bp} - 6'd1;
          end

          // ----------------------------------------------------------------------------
          // ld  [7 x or y | 6-0 value]   load a counter with 0-127
          // ----------------------------------------------------------------------------
          OP_LD: if (a[7]) n_y = {1'b0, a[6:0]}; else n_x = {1'b0, a[6:0]};

          // ----------------------------------------------------------------------------
          // pull / push  [3 nowait | 2-1 where | 0 push]
          //   push: hand isr to the host and clear it. Never waits.
          //   pull: take the host's byte, into osr (where 0), x (1) or y (2).
          //     With no byte waiting, stall (normal) or carry on with b = 0 (nowait, v1).
          //     With nowait and a byte, b = 1.
          // ----------------------------------------------------------------------------
          OP_FIFO: begin
            if (a[0]) begin
              rx_push = 1'b1; rx_data = isr; n_isr = 8'd0; n_icnt = 3'd0;
            end else if (tx_valid) begin
              tx_pop = 1'b1;
              case (a[2:1])
                2'd1: n_x = tx_data;
                2'd2: n_y = tx_data;
                default: begin n_osr = tx_data; n_ocnt = 4'd8; end   // 8 bits ready for out rep
              endcase
              if (a[3]) n_b = 1'b1;
            end else if (a[3]) n_b = 1'b0;                  // nowait: no byte, no stall
            else stall = 1'b1;                              // wait for the host
          end

          // ----------------------------------------------------------------------------
          // ctl (v1)  [11-8 sub-operation | 7-0 operand]   set-up work; never has a delay
          // ----------------------------------------------------------------------------
          OP_CTL: begin
            post = 5'd0;
            case (sub)
              // mov osr, n: put a constant byte in osr, 8 bits to send (USB SYNC, PIDs)
              4'd0: begin n_osr = a; n_ocnt = 4'd8; end

              // mov x, n / mov y, n: load a counter with 0-255
              4'd1: n_x = a;
              4'd2: n_y = a;

              // crc usb5 | usb16 | eth | off: pick a CRC (operand bits 1-0) and start it
              4'd3: begin n_crcm = a[1:0]; n_crc = crc_init(a[1:0]); n_crem = crc_width(a[1:0]); n_fed = 1'b0; end

              // crcok: b = 1 if what came in was a correct message plus its CRC (the register
              // holds the residue), or if nothing came in at all
              4'd4: n_b = !fed || crc == crc_res(crcm);

              // mov osr, crc: load the next 8 CRC bits (or what is left, if fewer), inverted
              // (all three CRCs are sent inverted), lowest first; out rep then sends exactly
              // that many. Call it 1, 2 or 4 times for CRC-5, CRC-16, CRC-32.
              4'd5: begin
                n8 = crem > 6'd8 ? 4'd8 : crem[3:0];
                n_osr = ~crc[7:0]; n_crc = crc >> 8; n_crem = crem - {2'b0, n8}; n_ocnt = n8;
              end

              // code mode, P, level: set up the line coder and the bit clock
              //   operand bits 1-0: 0 plain, 1 NRZI, 2 Manchester, 3 NRZI + hunt for SYNC
              //   bit 2: the line's starting level.   bits 7-3: P, the bit period in ticks
              4'd6: begin
                n_mode = a[1:0];
                n_lvl = a[2]; n_bp = a[7:3]; n_ones = 3'd0; n_icnt = 3'd0;
              end

              // bits n: out rep sends only n bits of osr this time (USB's 7-bit address and
              // 4-bit endpoint)
              4'd7: n_ocnt = a[3:0];

              // eop pin: USB end of packet on pin (D-) and pin+1 (D+). Four parts, one per
              // visit; `stall` keeps pc here until the last part. Each part waits for the
              // bit clock first.
              4'd8: begin
                if (pt != 6'd0) stall = 1'b1;
                else if (ep == 2'd0 && mode[0] && ones == 3'd6) begin
                  // part 0: six 1s were just sent, so the inserted 0 is still owed: send it
                  n_lvl = ~lvl; n_out[pin] = ~lvl; n_out[pin1] = lvl; n_oe[pin] = 1'b1; n_oe[pin1] = 1'b1;
                  n_ones = 3'd0; n_pt = {1'b0, bp} - 6'd1; stall = 1'b1;
                end else if (ep == 2'd0) begin
                  // part 1: SE0 (both lines low) for 2 bits
                  n_out[pin] = 1'b0; n_out[pin1] = 1'b0; n_oe[pin] = 1'b1; n_oe[pin1] = 1'b1;
                  n_ep = 2'd1; n_pt = {bp, 1'b0} - 6'd1; stall = 1'b1;
                end else if (ep == 2'd1) begin
                  // part 2: J (the idle state: D- high, D+ low at low speed) for 1 bit
                  n_out[pin] = 1'b1; n_out[pin1] = 1'b0; n_oe[pin] = 1'b1; n_oe[pin1] = 1'b1;
                  n_ep = 2'd2; n_pt = {1'b0, bp} - 6'd1; stall = 1'b1;
                end else begin
                  // part 3: let go of both lines (the pull-up resistor holds J); done
                  n_oe[pin] = 1'b0; n_oe[pin1] = 1'b0; n_lvl = 1'b1; n_ep = 2'd0;
                end
              end

              // push b: send 0 or 1 to the host as a status byte (USB: "answer good?")
              4'd9: begin rx_push = 1'b1; rx_data = {7'd0, b}; end

              // side-set set-up (the assembler puts it in slot 0 from `.side`):
              //   operand bit 4 on, bit 3 open drain, bits 2-0 pin
              4'd10: begin n_sen = a[4]; n_spin = a[2:0]; n_sod = a[3]; end

              // 11-15: halt (stall forever), like v0's instruction 7
              default: stall = 1'b1;
            endcase
          end
        endcase

        // ---- step 5: the CRC unit takes in one bit, if out/in asked for it ----
        // One step of a right-shifting (reflected) CRC: shift right, and if the bit that
        // falls out differs from the new bit, XOR in the polynomial.
        if (crc_go && crcm != 2'd0) begin
          n_crc = (crc >> 1) ^ ((crc[0] ^ crc_in) ? crc_poly(crcm) : 32'd0); n_fed = 1'b1;
        end

        // ---- step 6: side-set ----
        // The side pin follows bit 12 of every instruction, on every tick the instruction is
        // tried, stalled or not, and wins over the instruction's own write to that pin. So an
        // SPI or I2C clock pin costs no instructions.
        if (sen) begin
          if (n_sod) begin n_out[n_spin] = 1'b0; n_oe[n_spin] = !sv; end    // open drain
          else begin n_out[n_spin] = sv; n_oe[n_spin] = 1'b1; end           // drive
        end

        // ---- step 7: finished? load its delay and move on ----
        // Only now does the delay start, which is why `wait 0, rx [29]` means "wait for the
        // edge, then 29 more ticks". `hold` keeps pc on the same instruction (rep).
        if (!stall) begin
          n_dly = post; n_pc = hold ? pc : nxt; n_wc = 5'd0;
        end
      end
    end
  end

  // ===================================================================================
  // STORE: on every clock edge, every register takes its next value (or resets)
  // ===================================================================================
  always @(posedge clk) begin
    if (!rst_n) begin
      pc <= 6'd0; dly <= 5'd0; wc <= 5'd0; x <= 8'd0; y <= 8'd0; osr <= 8'd0; isr <= 8'd0; b <= 1'b0;
      pin_out <= 8'd0; pin_oe <= 8'd0; sen <= 1'b0; sod <= 1'b0; spin <= 3'd0; mode <= 2'd0;
      bp <= 5'd0; lvl <= 1'b0; ones <= 3'd0; icnt <= 3'd0; ocnt <= 4'd0; pt <= 6'd0; ep <= 2'd0;
      mpend <= 1'b0; mpair <= 1'b0; mpin <= 3'd0; crcm <= 2'd0; crc <= 32'd0; crem <= 6'd0; fed <= 1'b0;
      prev <= 1'b1;
    end else begin
      pc <= n_pc; dly <= n_dly; wc <= n_wc; x <= n_x; y <= n_y; osr <= n_osr; isr <= n_isr; b <= n_b;
      pin_out <= n_out; pin_oe <= n_oe; sen <= n_sen; sod <= n_sod; spin <= n_spin; mode <= n_mode;
      bp <= n_bp; lvl <= n_lvl; ones <= n_ones; icnt <= n_icnt; ocnt <= n_ocnt; pt <= n_pt;
      ep <= n_ep; mpend <= n_mpend; mpair <= n_mpair; mpin <= n_mpin; crcm <= n_crcm; crc <= n_crc;
      crem <= n_crem; fed <= n_fed; prev <= n_prev;
    end
  end

endmodule
`default_nettype wire
