// Random co-simulation: reference (renamed te16_ref) vs new te16_core, every input random
// every clock (div changes, run toggles, resets, writes while running). Compares each clock.
`default_nettype none
module tb_cosim;
  reg clk = 0, rst_n, run, prog_we, tx_valid; reg [5:0] prog_addr; reg [15:0] prog_data, div;
  reg [7:0] pin_in, tx_data;
  wire [7:0] po_a, oe_a, rx_a, po_b, oe_b, rx_b; wire pop_a, psh_a, pop_b, psh_b;
  integer i, n, errs = 0, seed, mode;
  te16_ref  a(clk, rst_n, div, run, prog_we, prog_addr, prog_data, pin_in, po_a, oe_a, tx_valid, tx_data, pop_a, psh_a, rx_a);
  te16_core b(clk, rst_n, div, run, prog_we, prog_addr, prog_data, pin_in, po_b, oe_b, tx_valid, tx_data, pop_b, psh_b, rx_b);
  always #5 clk = ~clk;
  initial begin
    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    rst_n = 0; run = 0; prog_we = 1; div = 1; pin_in = 0; tx_valid = 0; tx_data = 0;
    for (i = 0; i < 64; i = i + 1) begin prog_addr = i; prog_data = $random(seed); @(negedge clk); end
    for (n = 0; n < 2000000; n = n + 1) begin
      mode = $random(seed) & 1023;
      rst_n    = (mode != 0);
      run      = ($random(seed) & 63) != 0;
      prog_we  = ($random(seed) & 255) == 0;  prog_addr = $random(seed); prog_data = $random(seed);
      if ((mode & 511) == 1) div = $random(seed) & ((mode & 512) ? 16'hffff : 16'h7);
      pin_in = ($random(seed) & 3) ? pin_in : $random(seed);
      tx_valid = $random(seed); tx_data = $random(seed);
      #1;
      if ({po_a, oe_a, rx_a, pop_a, psh_a} !== {po_b, oe_b, rx_b, pop_b, psh_b} ||
          {a.pc, a.dly, a.x, a.y, a.osr, a.isr, a.b, a.divcnt} !== {b.pc, b.dly, b.x, b.y, b.osr, b.isr, b.b, b.divcnt}) begin
        errs = errs + 1; if (errs < 5) $display("DIFF at %0d pc %0d/%0d", n, a.pc, b.pc);
      end
      @(negedge clk);
    end
    $display("COSIM %s errs=%0d", errs ? "FAIL" : "PASS", errs); $finish;
  end
endmodule
