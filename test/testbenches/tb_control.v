// Checks the parts of polyglot_core the software model does not cover: reset, stop and start,
// loading, and the divider. Prints CONTROL PASS, or one FAIL line per broken rule.
`timescale 1ns/1ps
`default_nettype none
module tb_control;
  reg clk = 0, rst_n = 0, run = 0, prog_we = 0;
  reg [5:0] prog_addr = 0; reg [15:0] prog_data = 0;
  reg [7:0] pin_in = 8'hff; reg [15:0] div = 16'd1;
  reg tx_valid = 0; reg [7:0] tx_data = 8'h00;
  wire [7:0] pin_out, pin_oe, rx_data; wire tx_pop, rx_push;
  integer fails = 0, i, n;
  reg [5:0] pc0; reg [7:0] oe0, out0, x0; reg [4:0] dly0;
  reg [7:0] seq_a [0:63]; reg [7:0] seq_b [0:63];

  polyglot_core dut(.clk(clk), .rst_n(rst_n), .div(div), .run(run),
    .prog_we(prog_we), .prog_addr(prog_addr), .prog_data(prog_data),
    .pin_in(pin_in), .pin_out(pin_out), .pin_oe(pin_oe),
    .tx_valid(tx_valid), .tx_data(tx_data), .tx_pop(tx_pop), .rx_push(rx_push), .rx_data(rx_data));
  always #10 clk = ~clk;

  task check(input cond, input [639:0] what);
    if (!cond) begin fails = fails + 1; $display("FAIL %0s", what); end
  endtask
  task write(input [5:0] a, input [15:0] w);
    begin prog_we = 1; prog_addr = a; prog_data = w; @(negedge clk); prog_we = 0; end
  endtask
  task cleared;
    begin
      check(dut.pc == 0 && dut.dly == 0 && dut.x == 0 && dut.y == 0, "reset clears pc, delay, x, y");
      check(dut.osr == 0 && dut.isr == 0 && dut.b == 0, "reset clears the shift registers and b");
      check(pin_oe == 0, "reset lets go of every pin");
    end
  endtask

  initial begin
    // 1. Reset. One clock edge with rst_n low is enough.
    @(negedge clk); cleared;
    rst_n = 1;

    // 2. Stopped engine does nothing, whatever is in memory or on the inputs.
    tx_valid = 1;
    for (i = 0; i < 20; i = i + 1) begin
      pin_in = i[7:0]; @(negedge clk);
      check(dut.pc == 0 && pin_oe == 0 && !tx_pop && !rx_push, "stopped engine stays still");
    end
    tx_valid = 0;

    // 3. Load: 0 set 0,1   1 set 1,0 [2]   2 ld x,3   3 set 0,0   4 set 0,1   5 jmp x--,3   6 set 2,1   7 jmp 7
    write(0, 16'h4008); write(1, 16'h4201); write(2, 16'hA003); write(3, 16'h4000);
    write(4, 16'h4008); write(5, 16'h0043); write(6, 16'h400A); write(7, 16'h0007);
    for (i = 8; i < 64; i = i + 1) write(i[5:0], 16'hE000);
    check(dut.pc == 0 && pin_oe == 0, "loading does not run the program");
    check(dut.mem[1] == 16'h4201 && dut.mem[63] == 16'hE000, "loaded words are stored");

    // 4. Run, recording the pins on every clock.
    run = 1;
    for (i = 0; i < 40; i = i + 1) begin @(negedge clk); seq_a[i] = pin_out & pin_oe | ~pin_oe; end
    check(dut.pc == 7 && pin_oe == 8'h07 && (pin_out & 8'h07) == 8'h05, "program reaches its end with the expected pins");

    // 5. Reset in the middle of a run: everything clears on the next edge, memory is kept.
    rst_n = 0; run = 0; @(negedge clk); cleared;
    check(dut.mem[1] == 16'h4201 && dut.mem[5] == 16'h0043, "reset keeps the program");
    rst_n = 1; run = 1;
    for (i = 0; i < 40; i = i + 1) begin @(negedge clk); seq_b[i] = pin_out & pin_oe | ~pin_oe; end
    n = 0; for (i = 0; i < 40; i = i + 1) if (seq_a[i] !== seq_b[i]) n = n + 1;
    check(n == 0, "the program runs the same way again after reset");

    // 6. Stop in the middle of a delay: nothing moves. Start again: it carries on.
    rst_n = 0; run = 0; @(negedge clk); rst_n = 1; run = 1;
    @(negedge clk); @(negedge clk); @(negedge clk);          // now inside the delay of word 1
    check(dut.dly != 0, "test reached a delay");
    run = 0; pc0 = dut.pc; oe0 = pin_oe; out0 = pin_out; x0 = dut.x; dly0 = dut.dly;
    for (i = 0; i < 10; i = i + 1) begin
      @(negedge clk);
      check(dut.pc == pc0 && pin_oe == oe0 && pin_out == out0 && dut.x == x0 && dut.dly == dly0, "stopped engine holds its state");
    end
    run = 1;
    for (i = 0; i < 40; i = i + 1) @(negedge clk);
    check(dut.pc == 7 && pin_oe == 8'h07 && (pin_out & 8'h07) == 8'h05, "engine finishes after being stopped and started");

    // 7. Divider: with div = N the same program takes N times as many clocks. div = 0 acts like 1.
    for (n = 0; n <= 5; n = n + 1) begin
      rst_n = 0; run = 0; div = n[15:0]; @(negedge clk); rst_n = 1; run = 1;
      i = 0;
      while (dut.pc != 7 && i < 1000) begin @(negedge clk); i = i + 1; end
      check(i == 18 * (n == 0 ? 1 : n), "divider scales the run time");   // 18 ticks to reach word 7
    end
    div = 16'd65535; rst_n = 0; run = 0; @(negedge clk); rst_n = 1; run = 1;
    for (i = 0; i < 65534; i = i + 1) @(negedge clk);
    check(dut.pc == 0 && pin_oe == 0, "largest divider: no tick before 65535 clocks");
    @(negedge clk);
    check(dut.pc == 1 && pin_oe == 8'h01, "largest divider: first tick on clock 65535");

    // 8. Writing a word while stopped changes what runs next.
    rst_n = 0; run = 0; div = 1; @(negedge clk); rst_n = 1;
    write(0, 16'h4011);                                       // set 1, z  (was set 0, 1)
    run = 1; @(negedge clk);
    check(pin_oe == 0 && dut.pc == 1, "reloaded word is the one that runs");

    if (fails == 0) $display("CONTROL PASS"); else $display("CONTROL FAILED: %0d", fails);
    $finish;
  end
endmodule
