// =====================================================================================
// TE-16 engine, instruction set v1. The instruction set is in docs/isa.md (sections 1-7 for v0,
// section 11 for what v1 adds).
//
// A small processor that runs a program of up to 64 instructions, one at a time, moving pins
// up and down and reading them. It does not run every clock: a "tick" comes once every `div`
// clocks, and the engine only acts on a tick. Each instruction takes 1 tick plus its delay.
//
// One instruction is 16 bits:
//   bits 15-13  op      which instruction
//   bits 12-8   delay   extra ticks after it (0-31). With side-set on, bit 12 is the side-set
//                       value and bits 11-8 the delay (0-15). For op 7 (ctl), bits 11-8 pick
//                       the sub-operation instead.
//   bits 7-0    arg     details; their meaning depends on the op
//
// v1 adds, next to the v0 registers: side-set, a line coder (NRZI with bit stuffing for USB,
// Manchester for Ethernet) with a bit clock, a CRC unit (CRC-5/USB, CRC-16/USB, CRC-32), byte
// counters for "rep", and instruction 7 (ctl) to set them up. A v0 program never touches them.
//
// How this file is built: one block of plain logic (always @*) works out the next value of every
// register for this tick, in the same order as the software model in tools/engine.js (Manchester
// mid-bit change, then the instruction, then side-set). One clocked block stores it.
// test/engine/lockstep.js runs both on the same programs and compares every register every tick.
//
// Verilog reminders: `always @*` is pure logic (nothing stored); inside it, `=` takes effect at
// once, so later lines see earlier ones, like the JavaScript. `always @(posedge clk)` stores.
// =====================================================================================
`default_nettype none

module te16_core (
    input  wire        clk,
    input  wire        rst_n,      // synchronous reset, active low. Clears everything but program memory
    input  wire [15:0] div,        // one tick every `div` clocks (0 behaves like 1)
    input  wire        run,        // 1 = run; 0 = hold still so the host can load a program

    input  wire        prog_we,    // program loading: write prog_data to slot prog_addr
    input  wire [5:0]  prog_addr,
    input  wire [15:0] prog_data,

    input  wire [7:0]  pin_in,     // pin levels, already cleaned by pin_sync.v
    output reg  [7:0]  pin_out,    // level each pin would drive
    output reg  [7:0]  pin_oe,     // 1 = drive it, 0 = let go

    input  wire        tx_valid,   // the host has a byte waiting...
    input  wire [7:0]  tx_data,    // ...this one
    output reg         tx_pop,     // 1 for one clock when pull takes it

    output reg         rx_push,    // 1 for one clock when a byte goes to the host...
    output reg  [7:0]  rx_data     // ...this one
);
  localparam OP_JMP = 3'd0, OP_WAIT = 3'd1, OP_SET = 3'd2, OP_OUT = 3'd3,
             OP_IN  = 3'd4, OP_LD   = 3'd5, OP_FIFO = 3'd6, OP_CTL = 3'd7;

  // ---- registers ----
  reg  [5:0]  pc;              // next instruction
  reg  [4:0]  dly;             // delay ticks left
  reg  [4:0]  wc;              // ticks a timed wait has waited
  reg  [7:0]  x, y;            // counters (8 bits: pull x / mov x load a whole byte)
  reg  [7:0]  osr, isr;        // send and receive shift registers
  reg         b;               // flag for jmp b
  reg         sen, sod;        // side-set: on, open drain
  reg  [2:0]  spin;            //           its pin
  reg  [1:0]  mode;            // line coder: 0 none, 1 NRZI, 2 Manchester
  reg         hunt;            // NRZI receive: still skipping a SYNC
  reg  [4:0]  bp;              // bit clock period in ticks (0 = off)
  reg         lvl;             // line level: last level sent (NRZI) or read
  reg  [2:0]  ones;            // 1s in a row (bit stuffing)
  reg  [2:0]  icnt;            // bits received into isr
  reg  [3:0]  ocnt;            // bits left in osr
  reg  [5:0]  pt;              // ticks until the next bit boundary
  reg  [1:0]  ep;              // eop: which part of the end of packet
  reg         mpend, mpair;    // Manchester: second half still to come, on a pair
  reg  [2:0]  mpin;            //             on this pin
  reg  [1:0]  crcm;            // CRC: 0 off, 1 CRC-5/USB, 2 CRC-16/USB, 3 CRC-32
  reg  [31:0] crc;
  reg  [5:0]  crem;            // CRC bits not yet moved out
  reg         fed;             // a bit has gone into the CRC since crc init
  reg  [7:0]  prev;            // pin levels at the last tick, to see edges

  // ---- program memory ----
  wire [15:0] w;
  te16_imem u_imem (.clk(clk), .we(prog_we), .waddr(prog_addr), .wdata(prog_data), .raddr(pc), .rdata(w));
`ifdef __ICARUS__
  wire [15:0] mem [0:63];      // for tb_control.v, which reads dut.mem[i]
  genvar gi;
  generate for (gi = 0; gi < 64; gi = gi + 1) begin : g_mem
    assign mem[gi] = u_imem.mem[gi];
  end endgenerate
`endif

  // ---- the tick ----
  reg  [15:0] divcnt;
  wire [15:0] divnxt = divcnt + 16'd1;
  wire tick = run && divnxt >= div;
  always @(posedge clk)
    if (!rst_n || !run || tick) divcnt <= 16'd0;
    else                        divcnt <= divnxt;

  // ---- decoding ----
  wire [2:0] op   = w[15:13];
  wire [7:0] a    = w[7:0];
  wire [2:0] pin  = a[2:0];
  wire [2:0] pin1 = pin + 3'd1;        // the pair's other pin (7 wraps to 0)
  wire [4:0] d    = sen ? {1'b0, w[11:8]} : w[12:8];
  wire       sv   = w[12];
  wire [3:0] sub  = w[11:8];
  wire       inbit = pin_in[pin];
  wire [5:0] half1 = (bp[4:1] == 4'd0) ? 6'd0 : {2'b0, bp[4:1]} - 6'd1;   // ticks to half a bit from now
  wire       paced = bp != 5'd0 && (op == OP_OUT || op == OP_IN);

  // CRC unit constants (reflected; RevEng catalogue)
  function [31:0] crc_poly(input [1:0] m);
    crc_poly = m == 2'd1 ? 32'h0000_0014 : m == 2'd2 ? 32'h0000_A001 : 32'hEDB8_8320;
  endfunction
  function [31:0] crc_init(input [1:0] m);
    crc_init = m == 2'd0 ? 32'd0 : m == 2'd1 ? 32'h0000_001F : m == 2'd2 ? 32'h0000_FFFF : 32'hFFFF_FFFF;
  endfunction
  function [31:0] crc_res(input [1:0] m);
    crc_res = m == 2'd0 ? 32'd0 : m == 2'd1 ? 32'h0000_0006 : m == 2'd2 ? 32'h0000_B001 : 32'hDEBB_20E3;
  endfunction
  function [5:0] crc_width(input [1:0] m);
    crc_width = m == 2'd0 ? 6'd0 : m == 2'd1 ? 6'd5 : m == 2'd2 ? 6'd16 : 6'd32;
  endfunction

  // ---- next state ----
  reg  [5:0]  n_pc, n_pt, n_crem;
  reg  [4:0]  n_dly, n_wc, n_bp;
  reg  [7:0]  n_x, n_y, n_osr, n_isr, n_out, n_oe, n_prev;
  reg         n_b, n_sen, n_sod, n_hunt, n_lvl, n_mpend, n_mpair, n_fed;
  reg  [2:0]  n_spin, n_ones, n_icnt, n_mpin;
  reg  [1:0]  n_mode, n_ep, n_crcm;
  reg  [3:0]  n_ocnt;
  reg  [31:0] n_crc;
  reg         stall, hold, take, bit_, v, timed, want, se0, done, fb;
  reg  [4:0]  post;
  reg  [5:0]  nxt;
  reg  [3:0]  n8;
  reg  [7:0]  mmask;

  always @* begin
    n_pc = pc; n_dly = dly; n_wc = wc; n_x = x; n_y = y; n_osr = osr; n_isr = isr; n_b = b;
    n_out = pin_out; n_oe = pin_oe; n_sen = sen; n_sod = sod; n_spin = spin; n_mode = mode;
    n_hunt = hunt; n_bp = bp; n_lvl = lvl; n_ones = ones; n_icnt = icnt; n_ocnt = ocnt; n_pt = pt;
    n_ep = ep; n_mpend = mpend; n_mpair = mpair; n_mpin = mpin; n_crcm = crcm; n_crc = crc;
    n_crem = crem; n_fed = fed; n_prev = prev;
    tx_pop = 1'b0; rx_push = 1'b0; rx_data = isr;
    stall = 1'b0; hold = 1'b0; take = 1'b0; bit_ = 1'b0; v = 1'b0; timed = 1'b0; want = 1'b0;
    se0 = 1'b0; done = 1'b0; fb = 1'b0; post = d; nxt = pc + 6'd1; n8 = 4'd0; mmask = 8'd0;

    if (rst_n && tick) begin
      n_prev = pin_in;
      n_pt   = pt != 6'd0 ? pt - 6'd1 : 6'd0;              // the bit clock runs every tick
      if (mpend && pt == {2'b0, bp[4:1]}) begin             // Manchester: the middle of the bit
        mmask = 8'd1 << mpin;
        if (mpair) mmask = mmask | (8'd1 << (mpin + 3'd1));
        n_out = n_out ^ mmask; n_mpend = 1'b0;
      end

      if (dly != 5'd0) n_dly = dly - 5'd1;                  // delay ticks: nothing else moves
      else begin
        if (paced && pt != 6'd0) begin                      // wait for the bit clock
          stall = 1'b1;
          if (op == OP_IN && (pin_in[pin] ^ prev[pin])) n_pt = half1;   // re-centre on an edge
        end else case (op)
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

          OP_WAIT: begin
            timed = a[4];
            want  = a[5] ? ~lvl : a[3];                     // "change": the opposite of the last level
            if (timed) post = 5'd0;                         // the delay field is the time limit
            if (inbit == want) begin
              if (timed) n_b = 1'b1;
              if (a[5] && bp != 5'd0) n_pt = half1;
            end else if (timed && wc >= d) n_b = 1'b0;     // gave up
            else begin stall = 1'b1; if (timed) n_wc = wc + 5'd1; end
          end

          OP_SET: if (a[4:3] != 2'd3) begin
            n_oe[pin] = !a[4];
            if (!a[4]) n_out[pin] = a[3];
            if (a[5]) begin n_oe[pin1] = !a[4]; if (!a[4]) n_out[pin1] = a[3]; end
          end

          OP_OUT: begin
            if (mode == 2'd1 && ones == 3'd6) begin         // NRZI: insert a 0, use no data
              n_lvl = ~lvl; n_out[pin] = ~lvl; n_oe[pin] = 1'b1;
              if (a[5]) begin n_out[pin1] = lvl; n_oe[pin1] = 1'b1; end
              n_ones = 3'd0; hold = 1'b1;
            end else begin
              bit_  = a[3] ? osr[7] : osr[0];
              n_osr = a[3] ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};
              if (ocnt != 4'd0) n_ocnt = ocnt - 4'd1;
              if (a[6] && crcm != 2'd0) begin
                fb = crc[0] ^ bit_; n_crc = (crc >> 1) ^ (fb ? crc_poly(crcm) : 32'd0); n_fed = 1'b1;
              end
              if (mode == 2'd1) begin
                n_lvl  = bit_ ? lvl : ~lvl;
                n_ones = bit_ ? ones + 3'd1 : 3'd0;
                n_out[pin] = n_lvl; n_oe[pin] = 1'b1;
                if (a[5]) begin n_out[pin1] = ~n_lvl; n_oe[pin1] = 1'b1; end
              end else if (mode == 2'd2) begin             // Manchester: first half is the opposite
                n_out[pin] = ~bit_; n_oe[pin] = 1'b1;
                if (a[5]) begin n_out[pin1] = bit_; n_oe[pin1] = 1'b1; end
                n_mpend = 1'b1; n_mpin = pin; n_mpair = a[5];
              end else if (a[4]) begin                      // open drain
                n_out[pin] = 1'b0; n_oe[pin] = ~bit_;
              end else begin
                n_out[pin] = bit_; n_oe[pin] = 1'b1;
                if (a[5]) begin n_out[pin1] = ~bit_; n_oe[pin1] = 1'b1; end
              end
              hold = a[7] && n_ocnt != 4'd0;               // rep: again until osr is empty
            end
            if (paced) n_pt = {1'b0, bp} - 6'd1;
          end

          OP_IN: begin
            if (mode == 2'd1) begin
              se0 = !inbit && !pin_in[pin1];
              n_b = se0;
              if (se0) done = 1'b1;
              else begin
                v = inbit == lvl;
                if (hunt) begin if (v) n_hunt = 1'b0; n_ones = 3'd0; end   // skip SYNC up to its last bit
                else if (ones == 3'd6) n_ones = 3'd0;                      // an inserted 0: drop it
                else begin
                  n_isr  = a[3] ? {isr[6:0], v} : {v, isr[7:1]};
                  n_ones = v ? ones + 3'd1 : 3'd0;
                  if (a[4] && crcm != 2'd0) begin
                    fb = crc[0] ^ v; n_crc = (crc >> 1) ^ (fb ? crc_poly(crcm) : 32'd0); n_fed = 1'b1;
                  end
                  n_icnt = icnt + 3'd1;
                  if (n_icnt == 3'd0) begin                 // a whole byte: straight to the host
                    rx_push = 1'b1; rx_data = n_isr; n_isr = 8'd0; done = 1'b1;
                  end
                end
              end
              n_lvl = inbit;
            end else begin
              n_isr = a[3] ? {isr[6:0], inbit} : {inbit, isr[7:1]};
              n_b = inbit; n_lvl = inbit;
              if (a[4] && crcm != 2'd0) begin
                fb = crc[0] ^ inbit; n_crc = (crc >> 1) ^ (fb ? crc_poly(crcm) : 32'd0); n_fed = 1'b1;
              end
              n_icnt = icnt + 3'd1; done = n_icnt == 3'd0;
            end
            hold = a[5] && !done;                           // rep: again until a byte is complete
            if (paced) n_pt = {1'b0, bp} - 6'd1;
          end

          OP_LD: if (a[7]) n_y = {1'b0, a[6:0]}; else n_x = {1'b0, a[6:0]};

          OP_FIFO: begin
            if (a[0]) begin rx_push = 1'b1; rx_data = isr; n_isr = 8'd0; n_icnt = 3'd0; end
            else if (tx_valid) begin
              tx_pop = 1'b1;
              case (a[2:1])
                2'd1: n_x = tx_data;
                2'd2: n_y = tx_data;
                default: begin n_osr = tx_data; n_ocnt = 4'd8; end
              endcase
              if (a[3]) n_b = 1'b1;
            end else if (a[3]) n_b = 1'b0;                  // nowait: no byte, no stall
            else stall = 1'b1;
          end

          OP_CTL: begin
            post = 5'd0;
            case (sub)
              4'd0: begin n_osr = a; n_ocnt = 4'd8; end                     // mov osr, n
              4'd1: n_x = a;                                                // mov x, n
              4'd2: n_y = a;                                                // mov y, n
              4'd3: begin n_crcm = a[1:0]; n_crc = crc_init(a[1:0]); n_crem = crc_width(a[1:0]); n_fed = 1'b0; end
              4'd4: n_b = !fed || crc == crc_res(crcm);                      // crcok
              4'd5: begin                                                   // mov osr, crc
                n8 = crem > 6'd8 ? 4'd8 : crem[3:0];
                n_osr = ~crc[7:0]; n_crc = crc >> 8; n_crem = crem - {2'b0, n8}; n_ocnt = n8;
              end
              4'd6: begin                                                   // code mode, P, level
                n_mode = a[1:0] == 2'd3 ? 2'd1 : a[1:0]; n_hunt = a[1:0] == 2'd3;
                n_lvl = a[2]; n_bp = a[7:3]; n_ones = 3'd0; n_icnt = 3'd0;
              end
              4'd7: n_ocnt = a[3:0];                                        // bits n
              4'd8: begin                                                   // eop pin
                if (pt != 6'd0) stall = 1'b1;
                else if (ep == 2'd0 && mode == 2'd1 && ones == 3'd6) begin  // a last inserted 0
                  n_lvl = ~lvl; n_out[pin] = ~lvl; n_out[pin1] = lvl; n_oe[pin] = 1'b1; n_oe[pin1] = 1'b1;
                  n_ones = 3'd0; n_pt = {1'b0, bp} - 6'd1; stall = 1'b1;
                end else if (ep == 2'd0) begin                             // SE0 for 2 bits
                  n_out[pin] = 1'b0; n_out[pin1] = 1'b0; n_oe[pin] = 1'b1; n_oe[pin1] = 1'b1;
                  n_ep = 2'd1; n_pt = {bp, 1'b0} - 6'd1; stall = 1'b1;
                end else if (ep == 2'd1) begin                             // J for 1 bit
                  n_out[pin] = 1'b1; n_out[pin1] = 1'b0; n_oe[pin] = 1'b1; n_oe[pin1] = 1'b1;
                  n_ep = 2'd2; n_pt = {1'b0, bp} - 6'd1; stall = 1'b1;
                end else begin                                             // let go of both
                  n_oe[pin] = 1'b0; n_oe[pin1] = 1'b0; n_lvl = 1'b1; n_ep = 2'd0;
                end
              end
              4'd9: begin rx_push = 1'b1; rx_data = {7'd0, b}; end          // push b
              4'd10: begin n_sen = a[4]; n_spin = a[2:0]; n_sod = a[3]; end // side-set setup
              default: stall = 1'b1;                                        // halt
            endcase
          end
        endcase

        // side-set: every tick the instruction is tried, stalled or not; wins over its own pin write
        if (sen) begin
          if (n_sod) begin n_out[n_spin] = 1'b0; n_oe[n_spin] = !sv; end
          else begin n_out[n_spin] = sv; n_oe[n_spin] = 1'b1; end
        end

        if (!stall) begin                    // done: load its delay, move on (or repeat it)
          n_dly = post; n_pc = hold ? pc : nxt; n_wc = 5'd0;
        end
      end
    end
  end

  // ---- store ----
  always @(posedge clk) begin
    if (!rst_n) begin
      pc <= 6'd0; dly <= 5'd0; wc <= 5'd0; x <= 8'd0; y <= 8'd0; osr <= 8'd0; isr <= 8'd0; b <= 1'b0;
      pin_out <= 8'd0; pin_oe <= 8'd0; sen <= 1'b0; sod <= 1'b0; spin <= 3'd0; mode <= 2'd0; hunt <= 1'b0;
      bp <= 5'd0; lvl <= 1'b0; ones <= 3'd0; icnt <= 3'd0; ocnt <= 4'd0; pt <= 6'd0; ep <= 2'd0;
      mpend <= 1'b0; mpair <= 1'b0; mpin <= 3'd0; crcm <= 2'd0; crc <= 32'd0; crem <= 6'd0; fed <= 1'b0;
      prev <= 8'hff;
    end else begin
      pc <= n_pc; dly <= n_dly; wc <= n_wc; x <= n_x; y <= n_y; osr <= n_osr; isr <= n_isr; b <= n_b;
      pin_out <= n_out; pin_oe <= n_oe; sen <= n_sen; sod <= n_sod; spin <= n_spin; mode <= n_mode;
      hunt <= n_hunt; bp <= n_bp; lvl <= n_lvl; ones <= n_ones; icnt <= n_icnt; ocnt <= n_ocnt; pt <= n_pt;
      ep <= n_ep; mpend <= n_mpend; mpair <= n_mpair; mpin <= n_mpin; crcm <= n_crcm; crc <= n_crc;
      crem <= n_crem; fed <= n_fed; prev <= n_prev;
    end
  end

endmodule
`default_nettype wire
