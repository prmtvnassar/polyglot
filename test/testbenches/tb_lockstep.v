// Replays the software model's per-tick pin inputs into te16_core and prints the engine's
// state after every tick, plus every byte it takes from or gives to the host.
// lockstep.js compares this output with the software model line by line.
`timescale 1ns/1ps
`default_nettype none
module tb_lockstep;
  reg clk = 0, rst_n = 0, run = 0, prog_we = 0;
  reg [5:0] prog_addr = 0; reg [15:0] prog_data = 0;
  reg [7:0] pin_in = 8'hff;
  reg [15:0] div = 16'd1;
  wire [7:0] pin_out, pin_oe, rx_data;
  wire tx_pop, rx_push;
  reg [15:0] prog [0:63];
  reg [7:0]  ins  [0:65535];
  reg [7:0]  txb  [0:4095];
  integer ntick, ntx, head, t, f, i, c, clocks, d;
  reg pop, psh; reg [7:0] pushed, pulled;
  wire tx_valid = head < ntx;

  te16_core dut(.clk(clk), .rst_n(rst_n), .div(div), .run(run),
    .prog_we(prog_we), .prog_addr(prog_addr), .prog_data(prog_data),
    .pin_in(pin_in), .pin_out(pin_out), .pin_oe(pin_oe),
    .tx_valid(tx_valid), .tx_data(txb[head[11:0]]), .tx_pop(tx_pop),
    .rx_push(rx_push), .rx_data(rx_data));

  always #10 clk = ~clk;

  initial begin
    $readmemh("prog.hex", prog);
    $readmemh("inputs.hex", ins);
    $readmemh("tx.hex", txb);
    if (!$value$plusargs("ticks=%d", ntick)) ntick = 0;
    if (!$value$plusargs("ntx=%d", ntx)) ntx = 0;
    if (!$value$plusargs("div=%d", d)) d = 1;
    div = d[15:0];
    clocks = (d == 0) ? 1 : d;                       // div = 0 must behave like div = 1
    head = 0;
    f = $fopen("rtl_trace.txt", "w");
    repeat (2) @(negedge clk);
    rst_n = 1;
    for (i = 0; i < 64; i = i + 1) begin            // load through the write port
      prog_we = 1; prog_addr = i[5:0]; prog_data = prog[i]; @(negedge clk);
    end
    prog_we = 0; run = 1;
    for (t = 0; t < ntick; t = t + 1) begin
      pin_in = ins[t];
      for (c = 0; c < clocks; c = c + 1) begin
        #1; pop = tx_pop; psh = rx_push; pushed = rx_data; pulled = txb[head[11:0]];
        if ((pop || psh) && c != clocks - 1) $fdisplay(f, "ERROR host handshake outside a tick");
        @(posedge clk); #1;
        if (pop) begin $fdisplay(f, "pull %02x", pulled); head = head + 1; end
        if (psh) $fdisplay(f, "push %02x", pushed);
        @(negedge clk);
      end
`ifdef V1
      $fdisplay(f, "%0d pc=%0d dly=%0d x=%0d y=%0d osr=%02x isr=%02x b=%0d oe=%02x out=%02x pt=%0d lvl=%0d ones=%0d icnt=%0d ocnt=%0d crc=%08x ep=%0d",
        t, dut.pc, dut.dly, dut.x, dut.y, dut.osr, dut.isr, dut.b, pin_oe, pin_out,
        dut.pt, dut.lvl, dut.ones, dut.icnt, dut.ocnt, dut.crc, dut.ep);
`else
      $fdisplay(f, "%0d pc=%0d dly=%0d x=%0d y=%0d osr=%02x isr=%02x b=%0d oe=%02x out=%02x",
        t, dut.pc, dut.dly, dut.x, dut.y, dut.osr, dut.isr, dut.b, pin_oe, pin_out);
`endif
    end
    $fclose(f);
    $finish;
  end
endmodule
