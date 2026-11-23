// TE-16 engine (docs/isa.md). One instruction per tick, and each one lasts 1 + delay ticks.
// Word: [15:13] op  [12:8] delay  [7:0] details. Program memory lives in te16_imem.v.
`default_nettype none
module te16_core (
    input  wire        clk,
    input  wire        rst_n,      // synchronous; clears everything except program memory
    input  wire [15:0] div,        // one tick every div clocks (0 behaves like 1)
    input  wire        run,        // 0 = hold, so the host can load the program
    input  wire        prog_we,
    input  wire [5:0]  prog_addr,
    input  wire [15:0] prog_data,
    input  wire [7:0]  pin_in,     // already synchronized pin levels
    output reg  [7:0]  pin_out,
    output reg  [7:0]  pin_oe,     // 1 = drive pin_out, 0 = let go
    input  wire        tx_valid,   // host has a byte for pull
    input  wire [7:0]  tx_data,
    output wire        tx_pop,     // high for the one clock pull takes tx_data
    output wire        rx_push,    // high for the one clock push hands over rx_data
    output wire [7:0]  rx_data
);
  localparam OP_JMP = 3'd0, OP_WAIT = 3'd1, OP_SET = 3'd2, OP_OUT = 3'd3,
             OP_IN  = 3'd4, OP_LD   = 3'd5, OP_FIFO = 3'd6, OP_HALT = 3'd7;

  reg  [5:0]  pc;
  reg  [4:0]  dly;
  reg  [6:0]  x, y;          // ld fills 7 bits and jmp never drops them below 0: bit 7 would always be 0
  reg  [7:0]  osr, isr;
  reg         b;
  wire [15:0] w;

  te16_imem u_imem (.clk(clk), .we(prog_we), .waddr(prog_addr), .wdata(prog_data),
                    .raddr(pc), .rdata(w));

`ifdef __ICARUS__
  // The testbenches (iverilog only) check loaded words as dut.mem[i]. This mirrors
  // te16_imem.v for them. Every other tool skips it, so it is never built into the chip.
  wire [15:0] mem [0:63];
  genvar gi;
  generate for (gi = 0; gi < 64; gi = gi + 1) begin : g_mem
    assign mem[gi] = u_imem.mem[gi];
  end endgenerate
`endif

  // ---- tick: the whole engine advances once every div clocks ----
  reg  [15:0] divcnt;
  wire [15:0] divnxt = divcnt + 16'd1;   // never wraps: divcnt stops at div - 1 <= 65534
  wire tick = run && divnxt >= div;
  always @(posedge clk)
    if (!rst_n || !run || tick) divcnt <= 16'd0;
    else                        divcnt <= divnxt;

  // ---- decode ----
  wire [2:0] op      = w[15:13];
  wire [4:0] delay   = w[12:8];
  wire [7:0] arg     = w[7:0];
  wire [2:0] pin     = arg[2:0];
  wire       level   = arg[3];          // wait: level to wait for. in/out: 1 = msb first
  wire       od      = arg[4];          // out: open drain
  wire [1:0] setmode = arg[4:3];        // set: 0 low, 1 high, 2 let go, 3 nothing
  wire [1:0] cond    = arg[7:6];        // jmp: always, x--, y--, b
  wire       is_push = arg[0];          // fifo: 0 pull, 1 push
  wire       pin_now = pin_in[pin];
  wire       out_bit = level ? osr[7] : osr[0];

  reg jump;
  always @* case (cond)
    2'd0:    jump = 1'b1;
    2'd1:    jump = x != 7'd0;
    2'd2:    jump = y != 7'd0;
    default: jump = b;
  endcase

  // A stalled instruction repeats every tick and changes nothing.
  wire stall = (op == OP_WAIT && pin_now != level)
            || (op == OP_FIFO && !is_push && !tx_valid)
            || (op == OP_HALT);
  // rst_n here too: with run high during reset, pull/push must not reach the host queues.
  wire exec  = rst_n && tick && dly == 5'd0 && !stall;

  assign tx_pop  = exec && op == OP_FIFO && !is_push;
  assign rx_push = exec && op == OP_FIFO &&  is_push;
  assign rx_data = isr;

  // ---- execute ----
  always @(posedge clk) begin
    if (!rst_n) begin
      pc <= 6'd0; dly <= 5'd0; x <= 7'd0; y <= 7'd0; osr <= 8'd0; isr <= 8'd0; b <= 1'b0;
      pin_out <= 8'd0; pin_oe <= 8'd0;
    end else if (tick && dly != 5'd0) begin
      dly <= dly - 5'd1;                               // holding: nothing else moves
    end else if (exec) begin
      dly <= delay;
      pc  <= pc + 6'd1;                                // wraps 63 -> 0
      case (op)
        OP_JMP: if (jump) begin
          pc <= arg[5:0];
          if (cond == 2'd1) x <= x - 7'd1;             // counters only drop when taken
          if (cond == 2'd2) y <= y - 7'd1;
        end
        OP_SET: if (setmode != 2'd3) begin               // 3 does nothing
          pin_oe[pin] <= !setmode[1];                    // 2 lets go
          if (!setmode[1]) pin_out[pin] <= setmode[0];   // 0 low, 1 high
        end
        OP_OUT: begin
          osr <= level ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};
          pin_out[pin] <= !od && out_bit;                // open drain: 0 pulls low, 1 lets go
          pin_oe[pin]  <= !od || !out_bit;
        end
        OP_IN: begin
          isr <= level ? {isr[6:0], pin_now} : {pin_now, isr[7:1]};
          b   <= pin_now;
        end
        OP_LD:   if (arg[7]) y <= arg[6:0]; else x <= arg[6:0];
        OP_FIFO: if (is_push) isr <= 8'd0; else osr <= tx_data;
        default: ;                                      // wait: done once it stops stalling
      endcase
    end
  end
endmodule
`default_nettype wire
