// TE-16 teaching engine core: one instruction per tick, 1 + delay ticks each.
// 16-bit words: [15:13] op  [12:8] delay  [7:0] operand.  64-word program RAM.
`default_nettype none
module te16_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] div,        // one tick every div clocks (0 behaves like 1)
    input  wire        run,        // 0 = hold, so the host can load the program
    input  wire        prog_we,
    input  wire [5:0]  prog_addr,
    input  wire [15:0] prog_data,
    input  wire [7:0]  pin_in,     // already synchronized pin levels
    output reg  [7:0]  pin_out,
    output reg  [7:0]  pin_oe,     // 1 = drive pin_out, 0 = release (Hi-Z)
    input  wire        tx_valid,   // host -> engine byte available (PULL)
    input  wire [7:0]  tx_data,
    output wire        tx_pop,
    output wire        rx_push,    // engine -> host byte (PUSH)
    output wire [7:0]  rx_data
);
  reg [15:0] mem [0:63];
  always @(posedge clk) if (prog_we) mem[prog_addr] <= prog_data;

  // clock divider: the whole engine advances on tick
  reg [15:0] divcnt;
  wire tick = run && (divcnt + 16'd1 >= div);
  always @(posedge clk)
    if (!rst_n || !run) divcnt <= 0;
    else divcnt <= tick ? 16'd0 : divcnt + 16'd1;

  reg [5:0] pc;
  reg [4:0] dly;
  reg [7:0] x, y, osr, isr;
  reg       b;

  wire [15:0] w   = mem[pc];       // combinational read: flip-flop RAM
  wire [2:0]  op  = w[15:13];
  wire [4:0]  d   = w[12:8];
  wire [7:0]  a   = w[7:0];
  wire [2:0]  pin = a[2:0];
  wire        msb = a[3];
  wire        inbit = pin_in[pin];
  wire        outbit = msb ? osr[7] : osr[0];

  wire stall = (op == 3'd1 && inbit != a[3])            // WAIT not satisfied
             || (op == 3'd6 && !a[0] && !tx_valid)       // PULL with nothing to pull
             || (op == 3'd7);                            // reserved: halt
  wire exec  = tick && dly == 0 && !stall;

  reg take;
  always @* case (a[7:6])
    2'd0: take = 1'b1;
    2'd1: take = x != 0;
    2'd2: take = y != 0;
    default: take = b;
  endcase

  assign tx_pop  = exec && op == 3'd6 && !a[0];
  assign rx_push = exec && op == 3'd6 &&  a[0];
  assign rx_data = isr;

  always @(posedge clk) begin
    if (!rst_n) begin
      pc <= 0; dly <= 0; x <= 0; y <= 0; osr <= 0; isr <= 0; b <= 0;
      pin_out <= 0; pin_oe <= 0;
    end else if (tick && dly != 0) begin
      dly <= dly - 5'd1;
    end else if (exec) begin
      dly <= d;
      pc  <= pc + 6'd1;
      case (op)
        3'd0: if (take) begin                                        // JMP
                pc <= a[5:0];
                if (a[7:6] == 2'd1) x <= x - 8'd1;
                if (a[7:6] == 2'd2) y <= y - 8'd1;
              end
        3'd2: case (a[4:3])                                          // SET
                2'd0: begin pin_oe[pin] <= 1'b1; pin_out[pin] <= 1'b0; end
                2'd1: begin pin_oe[pin] <= 1'b1; pin_out[pin] <= 1'b1; end
                2'd2: pin_oe[pin] <= 1'b0;
                default: ;
              endcase
        3'd3: begin                                                  // OUT
                osr <= msb ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};
                if (a[4]) begin pin_out[pin] <= 1'b0; pin_oe[pin] <= ~outbit; end
                else      begin pin_out[pin] <= outbit; pin_oe[pin] <= 1'b1; end
              end
        3'd4: begin                                                  // IN
                isr <= msb ? {isr[6:0], inbit} : {inbit, isr[7:1]};
                b   <= inbit;
              end
        3'd5: if (a[7]) y <= {1'b0, a[6:0]}; else x <= {1'b0, a[6:0]};  // LD
        3'd6: if (a[0]) isr <= 8'd0; else osr <= tx_data;            // PUSH / PULL
        default: ;                                                   // WAIT: nothing to do
      endcase
    end
  end
endmodule
