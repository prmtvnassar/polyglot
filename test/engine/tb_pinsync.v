// Checks src/pin_sync.v: every pin arrives exactly 2 clocks after it changes, no sooner, no later.
// Prints PINSYNC PASS, or one FAIL line per wrong clock.
`timescale 1ns/1ps
`default_nettype none
module tb_pinsync;
  reg clk = 0; reg [7:0] raw = 8'h00; wire [7:0] clean;
  reg [7:0] sent [0:299];
  integer i, fails = 0;
  pin_sync dut(.clk(clk), .pin_raw(raw), .pin_clean(clean));
  always #10 clk = ~clk;
  initial begin
    for (i = 0; i < 300; i = i + 1) begin
      @(negedge clk);
      if (i >= 2 && clean !== sent[i-2]) begin
        fails = fails + 1; $display("FAIL clock %0d: got %02x, expected %02x", i, clean, sent[i-2]);
      end
      raw = (i % 3 == 0) ? 8'h00 : (i % 3 == 1) ? 8'hff : $random;  // all-change edges plus random
      sent[i] = raw;
    end
    if (fails == 0) $display("PINSYNC PASS");
    $finish;
  end
endmodule
