// Replays the JS model's per-tick inputs into te16_core (div = 1) and prints its state after every tick.
`timescale 1ns/1ps
module tb_lockstep;
  reg clk = 0, rst_n = 0, run = 0, prog_we = 0;
  reg [5:0] prog_addr = 0; reg [15:0] prog_data = 0;
  reg [7:0] pin_in = 8'hff;
  wire [7:0] pin_out, pin_oe, rx_data;
  wire tx_pop, rx_push;
  reg [15:0] prog [0:63];
  reg [7:0]  ins  [0:4095];
  reg [7:0]  txb  [0:15];
  integer ntick, ntx, head, t, f, i;
  wire tx_valid = head < ntx;

  te16_core dut(.clk(clk), .rst_n(rst_n), .div(16'd1), .run(run),
    .prog_we(prog_we), .prog_addr(prog_addr), .prog_data(prog_data),
    .pin_in(pin_in), .pin_out(pin_out), .pin_oe(pin_oe),
    .tx_valid(tx_valid), .tx_data(txb[head[3:0]]), .tx_pop(tx_pop),
    .rx_push(rx_push), .rx_data(rx_data));

  always #10 clk = ~clk;

  initial begin
    $readmemh("prog.hex", prog);
    $readmemh("inputs.hex", ins);
    $readmemh("tx.hex", txb);
    if (!$value$plusargs("ticks=%d", ntick)) ntick = 0;
    if (!$value$plusargs("ntx=%d", ntx)) ntx = 0;
    head = 0;
    f = $fopen("rtl_trace.txt", "w");
    @(negedge clk); rst_n = 1;
    for (i = 0; i < 64; i = i + 1) begin          // load through the write port
      prog_we = 1; prog_addr = i; prog_data = prog[i]; @(negedge clk);
    end
    prog_we = 0; run = 1;
    for (t = 0; t < ntick; t = t + 1) begin
      pin_in = ins[t];
      @(posedge clk);
      if (tx_pop) head = head + 1;
      #1;
      $fdisplay(f, "%0d pc=%0d dly=%0d x=%0d y=%0d osr=%02x isr=%02x b=%0d oe=%02x out=%02x",
        t, dut.pc, dut.dly, dut.x, dut.y, dut.osr, dut.isr, dut.b, pin_oe, pin_out & pin_oe);
      @(negedge clk);
    end
    $fclose(f);
    $finish;
  end
endmodule
