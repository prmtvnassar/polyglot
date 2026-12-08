// fpga/cmod_a7/cmod_top.v with spi_to_uart.asm, a wire from MOSI (JA2) to MISO (JA3), and a
// UART decoder on the USB serial pin: the bytes must come out 0, 255, 254, ...
// Run: see fpga/cmod_a7/Makefile (sim). SIM feeds the 60 MHz clock in directly.
`timescale 1ns / 1ps
`default_nettype none
module tb_cmod_a7;
  reg clk = 1'b0;
  always #8.333 clk = ~clk;
  reg btn0 = 1'b0;
  wire [1:0] led;
  wire       tx;
  wire [3:0] ja;
  cmod_top dut (.clk(clk), .btn0(btn0), .led(led), .uart_rxd_out(tx), .ja(ja));
  assign ja[2] = ja[1];                  // the jumper wire

  localparam BIT = 37 * 14;              // clocks per UART bit
  integer i, n;
  reg [7:0] b, want;
  initial begin
    want = 8'd0;
    for (n = 0; n < 8; n = n + 1) begin
      @(negedge tx);                     // start bit
      repeat (BIT / 2) @(posedge clk);
      if (tx !== 1'b0) begin $display("FAIL: start bit glitch"); $finish; end
      for (i = 0; i < 8; i = i + 1) begin repeat (BIT) @(posedge clk); b[i] = tx; end
      repeat (BIT) @(posedge clk);
      if (tx !== 1'b1) begin $display("FAIL: no stop bit after byte %0d", n); $finish; end
      if (b !== want) begin $display("FAIL: byte %0d is %0d, want %0d", n, b, want); $finish; end
      want = want - 8'd1;
    end
    $display("CMOD PASS: 8 bytes 0, 255, ... 249 through SPI and out on UART");
    $finish;
  end
  initial begin #20000000; $display("FAIL: timeout"); $finish; end
endmodule
`default_nettype wire
