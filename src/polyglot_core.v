// polyglot_core engine (docs/isa.md sections 4 and 11). One instruction per tick.
`default_nettype none
module polyglot_core (
    input  wire        clk, rst_n, run,
    input  wire [15:0] div,               // one tick every div clocks (0 acts as 1)
    input  wire        prog_we,
    input  wire [5:0]  prog_addr,
    input  wire [15:0] prog_data,
    input  wire [7:0]  pin_in,
    output reg  [7:0]  pin_out, pin_oe,
    input  wire        tx_valid,
    input  wire [7:0]  tx_data,
    output wire        tx_pop,
    output wire        rx_push,
    output wire [7:0]  rx_data
);
  reg [15:0] mem [0:63];
  reg [15:0] divcnt;
  reg [5:0]  pc;
  reg [4:0]  dly, wc;                      // wc: ticks a timed wait has waited
  reg [7:0]  x, y, osr, isr;
  reg [3:0]  ocnt;                         // bits left to send
  reg [2:0]  icnt, spin;                   // icnt: bits received; spin: side-set pin
  reg        b, sen, sod;                  // sen: side-set on; sod: side-set open drain
  reg        par;                          // parity of the bits sent and received since the last pull, push or mov b, par
  reg [5:0]  rpc;                          // return address for call
  integer    i;

  always @(posedge clk) if (prog_we) mem[prog_addr] <= prog_data;

  wire tick = run && divcnt[15:1] == 15'd0;
  always @(posedge clk) divcnt <= (!run || tick) ? div : divcnt - 16'd1;

  wire [15:0] w    = mem[pc];
  wire [2:0]  op   = w[15:13];
  wire [3:0]  sub  = w[11:8];
  wire [7:0]  a    = w[7:0];
  wire        sv   = w[12];                // side-set value
  wire [4:0]  d    = sen ? {1'b0, w[11:8]} : w[12:8];
  wire [2:0]  pin  = a[2:0], pin1 = pin + 3'd1;
  wire        inb  = pin_in[pin];
  wire JMP = op == 3'd0, WAIT = op == 3'd1, SET = op == 3'd2, OUT = op == 3'd3,
       IN  = op == 3'd4, FIFO = op == 3'd6, CTL = op == 3'd7;

  wire ex   = tick && dly == 5'd0;

  // jmp [7:6] 0 always, 1 x--, 2 y--, 3 b  [5:0] address
  wire take = a[7] ? (a[6] ? b : y != 8'd0) : (!a[6] || x != 8'd0);
  // wait [4] timed [3] level [2:0] pin
  wire wok  = inb == a[3];
  wire wend = wok || (a[4] && wc == d);
  // out [7] rep [5] pair [4] open drain [3] msb [2:0] pin
  wire obit = a[3] ? osr[7] : osr[0];
  wire [7:0] osr_sh = a[3] ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};
  wire od   = a[4];
  wire oval = obit && !od;
  // in [5] rep [4] invert [3] msb [2:0] pin
  wire       ibit   = inb ^ a[4];
  wire       ifull  = icnt == 3'd7;
  wire [7:0] isr_sh = a[3] ? {isr[6:0], ibit} : {ibit, isr[7:1]};

  wire stall = (WAIT && !wend) || (FIFO && !a[0] && !tx_valid);
  wire hold  = OUT ? a[7] && ocnt[3:1] != 3'd0 : IN && a[5] && !ifull;
  wire [4:0] post = (CTL || (WAIT && a[4])) ? 5'd0 : d;

  // pin writes: pin, pin+1 (pair, both), then the side-set pin
  wire wa   = SET || OUT;
  wire wb   = (SET && a[5]) || (OUT && a[5] && !od);
  wire ea   = SET ? !a[4] : !(od && obit);
  wire eb   = !(SET && a[4]);
  wire va   = SET ? a[3] : oval;
  wire vb   = SET ? a[3] : ~oval;
  wire keep = !OUT && !ea;                 // letting go leaves pin_out alone
  // mov (ctl 3) copies register a[6:4] into register a[1:0]: 0 osr, 1 x, 2 y, 3 isr, 4 all input pins, 5 zero
  wire [7:0] msrc = a[6] ? (a[4] ? 8'd0 : pin_in) : a[5] ? (a[4] ? isr : y) : (a[4] ? x : osr);
  wire       sset = CTL && sub == 4'd10;
  wire       CALL = CTL && sub == 4'd8, RET = CTL && sub == 4'd11;
  wire [2:0] sp   = sset ? a[2:0] : spin;
  wire       so   = sset ? a[3] : sod;

  assign tx_pop  = ex && FIFO && !a[0] && tx_valid;
  assign rx_push = ex && ((FIFO && a[0]) || (CTL && sub == 4'd9));
  assign rx_data = CTL ? {7'd0, b} : isr;

  always @(posedge clk)
    if (!rst_n) begin
      {pc, dly, wc, x, y, osr, isr, b, sen, icnt, ocnt, par, rpc} <= 0;
      pin_out <= 8'd0; pin_oe <= 8'd0;
    end else if (tick) begin
      if (dly != 5'd0) dly <= dly - 5'd1;
      else begin
        case (op)
          3'd0: if (take) begin
            if (a[7:6] == 2'd1) x <= x - 8'd1;
            if (a[7:6] == 2'd2) y <= y - 8'd1;
          end
          3'd1: if (a[4]) begin if (wend) b <= wok; else wc <= wc + 5'd1; end
          3'd3: begin
            osr <= osr_sh;
            if (ocnt != 4'd0) ocnt <= ocnt - 4'd1;
            par <= par ^ obit;
          end
          3'd4: begin b <= ibit; isr <= isr_sh; icnt <= icnt + 3'd1; par <= par ^ ibit; end
          // ld [7] x or y [6:0] value
          3'd5: if (a[7]) y <= {1'b0, a[6:0]}; else x <= {1'b0, a[6:0]};
          // pull/push [2:1] 0 osr, 1 x, 2 y [0] push
          3'd6: if (a[0]) begin isr <= 8'd0; icnt <= 3'd0; par <= 1'b0; end
          else if (tx_valid) begin par <= 1'b0; case (a[2:1])
            2'd1: x <= tx_data;
            2'd2: y <= tx_data;
            default: begin osr <= tx_data; ocnt <= 4'd8; end
          endcase end
          // ctl [11:8] sub-operation [7:0] operand
          3'd7: case (sub)
            4'd0: begin osr <= a; ocnt <= 4'd8; end
            4'd1: x <= a;
            4'd2: y <= a;
            4'd3: case (a[1:0])
              2'd0: begin osr <= msrc; ocnt <= 4'd8; end
              2'd1: x <= msrc;
              2'd2: y <= msrc;
              default: isr <= msrc;
            endcase
            4'd4: begin                                 // out b: the next OSR bit into b, no pin
              b <= obit; par <= par ^ obit; osr <= osr_sh;
              if (ocnt != 4'd0) ocnt <= ocnt - 4'd1;
            end
            4'd5: begin b <= par; par <= 1'b0; end      // mov b, par
            4'd7: ocnt <= a[3:0];
            4'd8: rpc <= 6'd1 + pc;                     // call: pc is set below
            4'd12: b <= isr == y;                       // cmp isr, y
            4'd10: begin sen <= a[4]; sod <= a[3]; spin <= a[2:0]; end
            default: ;                                 // 9 push b: rx_push only; the rest reserved
          endcase
          default: ;                                   // set: pins only
        endcase
        for (i = 0; i < 8; i = i + 1) begin
          if (wa && pin  == i[2:0]) begin pin_oe[i] <= ea; if (!keep) pin_out[i] <= va; end
          if (wb && pin1 == i[2:0]) begin pin_oe[i] <= eb; if (!keep) pin_out[i] <= vb; end
          if (sen && sp  == i[2:0]) begin pin_oe[i] <= !(so && sv); pin_out[i] <= sv && !so; end
        end
        if (!stall) begin
          dly <= post; wc <= 5'd0;
          if (!hold) pc <= RET ? rpc : (CALL || JMP && take) ? a[5:0] : pc + 6'd1;
        end
      end
    end
endmodule
`default_nettype wire
