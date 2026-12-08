// Cmod A7-35T: one polyglot_core engine at 60 MHz, its program built into the image (no host).
// The Makefile assembles ASM (default firmware/v1/spi_to_uart.asm) into program.vh.
// Engine pins: 0 = the board's USB serial (the PC receives), 4-7 = Pmod JA 1-4.
`default_nettype none
module cmod_top (
    input  wire       clk,            // 12 MHz oscillator
    input  wire       btn0,           // hold to restart the program
    output wire [1:0] led,            // 0: running, 1: engine pin 7 low (SPI selected)
    inout  wire       uart_rxd_out,   // engine pin 0
    inout  wire [3:0] ja              // engine pins 4-7 (spi_to_uart: SCK, MOSI, MISO, CS)
);
`include "program.vh"                 // DIV and rom(i)

  // 12 MHz x 60 / 12 = 60 MHz, the chip's clock, so every .div stays the same
  wire clk60, locked;
`ifdef SIM
  assign clk60 = clk; assign locked = 1'b1;
`else
  wire fb, c0;
  MMCME2_BASE #(.CLKIN1_PERIOD(83.333), .CLKFBOUT_MULT_F(60.0), .CLKOUT0_DIVIDE_F(12.0)) mmcm (
      .CLKIN1(clk), .CLKFBIN(fb), .CLKFBOUT(fb), .CLKOUT0(c0), .LOCKED(locked),
      .RST(1'b0), .PWRDWN(1'b0));
  BUFG bufg (.I(c0), .O(clk60));
`endif

  // After the clock locks, write the 64 program words, then let the engine run.
  reg  [6:0] n = 7'd0;                // words written
  wire       loading = locked && !n[6];
  always @(posedge clk60) if (loading) n <= n + 7'd1;
  wire       btn_s;
  pin_sync #(.W(1)) sync_btn (.clk(clk60), .pin_raw(btn0), .pin_clean(btn_s));
  wire       go = n[6] && !btn_s;

  wire [7:0] pin_in, pout, poe;
  pin_sync #(.W(8)) sync_pins (.clk(clk60), .pin_raw({ja, 3'b111, uart_rxd_out}), .pin_clean(pin_in));
  polyglot_core core (
      .clk(clk60), .rst_n(go), .run(go), .div(DIV),
      .prog_we(loading), .prog_addr(n[5:0]), .prog_data(rom(n[5:0])),
      .pin_in(pin_in), .pin_out(pout), .pin_oe(poe),
      .tx_valid(1'b0), .tx_data(8'd0), .tx_pop(), .rx_push(), .rx_data());

  assign uart_rxd_out = poe[0] ? pout[0] : 1'bz;
  genvar k;
  generate for (k = 0; k < 4; k = k + 1) begin : g_ja
    assign ja[k] = poe[4 + k] ? pout[4 + k] : 1'bz;
  end endgenerate
  assign led = {poe[7] && !pout[7], go};
endmodule
`default_nettype wire
