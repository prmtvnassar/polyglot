// Clock-by-clock trace of te16_core for the visualization. Per clock, prints the state and the
// combinational signals as they stand just before the rising edge (what the edge will act on).
`timescale 1ns/1ps
module tb_viz;
  reg clk = 0, rst_n = 0, run = 0, prog_we = 0;
  reg [5:0] prog_addr = 0; reg [15:0] prog_data = 0;
  reg [7:0] pin_in = 8'hff;
  reg [15:0] div;
  wire [7:0] pin_out, pin_oe, rx_data;
  wire tx_pop, rx_push;
  reg [15:0] prog [0:63];
  reg [7:0]  ins  [0:4095];
  reg [7:0]  txb  [0:15];
  integer ntick, ntx, late, loop, head, tk, c, f, i, pop, tkk;
  wire tx_valid = head < ntx && c >= late;

  te16_core dut(.clk(clk), .rst_n(rst_n), .div(div), .run(run),
    .prog_we(prog_we), .prog_addr(prog_addr), .prog_data(prog_data),
    .pin_in(pin_in), .pin_out(pin_out), .pin_oe(pin_oe),
    .tx_valid(tx_valid), .tx_data(txb[head[3:0]]), .tx_pop(tx_pop),
    .rx_push(rx_push), .rx_data(rx_data));

  always #10 clk = ~clk;

  initial begin
    $readmemh("prog.hex", prog);
    $readmemh("inputs.hex", ins);
    $readmemh("tx.hex", txb);
    if (!$value$plusargs("div=%d", div)) div = 3;
    if (!$value$plusargs("ticks=%d", ntick)) ntick = 0;
    if (!$value$plusargs("ntx=%d", ntx)) ntx = 0;
    if (!$value$plusargs("late=%d", late)) late = 0;
    if (!$value$plusargs("loop=%d", loop)) loop = 0;
    head = 0; tk = 0; c = 0;
    f = $fopen("rtl.txt", "w");
    @(negedge clk); rst_n = 1;
    for (i = 0; i < 64; i = i + 1) begin
      prog_we = 1; prog_addr = i; prog_data = prog[i]; @(negedge clk);
    end
    prog_we = 0; run = 1;
    for (c = 0; tk < ntick; c = c + 1) begin
      pin_in = loop ? {7'h7f, pin_oe[0] ? pin_out[0] : 1'b1} : ins[tk];
      #1;
      $fdisplay(f, "%0d %0d %0d %0d %04x %0d %0d %0d %0d %0d %0d %02x %02x %0d %02x %02x %02x %0d %0d %0d %0d %0d %0d %02x",
        c, dut.divcnt, dut.tick, dut.pc, dut.w, dut.dly, dut.stall, dut.exec, dut.take,
        dut.x, dut.y, dut.osr, dut.isr, dut.b, pin_in, pin_out, pin_oe,
        tx_valid, tx_pop, rx_push, dut.inbit, dut.outbit, head, txb[head[3:0]]);
      pop = tx_pop; tkk = dut.tick;
      @(posedge clk);
      if (pop) head = head + 1;
      if (tkk) tk = tk + 1;
      @(negedge clk);
    end
    // one more line: the state after the last edge
    #1;
    $fdisplay(f, "%0d %0d %0d %0d %04x %0d %0d %0d %0d %0d %0d %02x %02x %0d %02x %02x %02x %0d %0d %0d %0d %0d %0d %02x",
      c, dut.divcnt, dut.tick, dut.pc, dut.w, dut.dly, dut.stall, dut.exec, dut.take,
      dut.x, dut.y, dut.osr, dut.isr, dut.b, pin_in, pin_out, pin_oe,
      tx_valid, tx_pop, rx_push, dut.inbit, dut.outbit, head, txb[head[3:0]]);
    $fclose(f);
    $finish;
  end
endmodule
