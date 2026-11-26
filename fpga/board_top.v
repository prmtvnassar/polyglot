// FPGA test of the whole chip (src/project.v) on the Tang Mega 138K core + NEO dock (task Y-09).
// No oscilloscope needed: at start-up this wrapper plays host. It loads firmware/uart_tx.asm through
// the chip's SPI loader, sets the divider and starts the engine, then keeps giving it a counting
// byte (0, 1, 2, ... 255, 0, ...). Engine pin 0 goes to the onboard debugger's serial line, so the
// laptop reads the bytes on the board's COM port at 115200 8N1 and checks each one is the last + 1.
// A wrong bit, a timing error or a lost byte breaks the count.
// LEDs on the core board (active low): DONE lights while the engine runs, READY blinks (clock alive).
`default_nettype none
module board_top (
    input  wire clk,        // 50 MHz, pin V22
    output wire uart_tx,    // to the debugger's serial port, pin U15
    output wire led_done,   // core-board LED "DONE", pin G11, low = on
    output wire led_ready   // core-board LED "READY", pin U12, low = on
);
  // ---- power-on reset: hold the chip in reset for 2^16 clocks (1.3 ms) ----
  reg [16:0] por = 17'd0;
  always @(posedge clk) if (!por[16]) por <= por + 17'd1;
  wire rst_n = por[16];

  // ---- the chip, exactly as on silicon ----
  reg        sck = 1'b0, copi = 1'b0, cs_n = 1'b1;
  wire [7:0] uo, uio_out, uio_oe;
  // Pins the engine lets go of read 1, as with a pull-up; driven pins read back their own level.
  wire [7:0] uio_in = (uio_out & uio_oe) | ~uio_oe;
  tt_um_prmtvnassar_protocol_emulator chip (
      .ui_in({5'b0, cs_n, copi, sck}), .uo_out(uo),
      .uio_in(uio_in), .uio_out(uio_out), .uio_oe(uio_oe),
      .ena(1'b1), .clk(clk), .rst_n(rst_n));

  assign uart_tx = uio_in[0];
  reg [24:0] beat = 25'd0;                             // 2^25 clocks = 0.67 s per half blink
  always @(posedge clk) beat <= beat + 25'd1;
  assign led_done  = ~uo[3];
  assign led_ready = beat[24];
  wire   tx_full = uo[1];

  // ---- the host script: 9-bit steps, {1, x} ends a transfer, {0, b} sends byte b ----
  // firmware/uart_tx.asm, assembled by tools/engine.js. The board clock is 50 MHz, so divider 31
  // gives 115200 baud here (the chip runs at 60 MHz and the firmware uses .div 37).
  function [15:0] prog(input [5:0] a);
    case (a)
      6'd0: prog = 16'h4008; 6'd1: prog = 16'hC000; 6'd2: prog = 16'hA007; 6'd3: prog = 16'h4D00;
      6'd4: prog = 16'h6C00; 6'd5: prog = 16'h0044; 6'd6: prog = 16'h4D08; 6'd7: prog = 16'h0001;
      default: prog = 16'h0000;                        // jmp 0, never reached
    endcase
  endfunction
  localparam END = 9'h100, LAST = 8'd139;
  reg  [7:0] step = 8'd0;                              // 0..139 load; then 140..142 repeat
  reg  [7:0] count = 8'd0;
  wire [7:0]  k = step - 8'd4;                         // byte index into the 128 program bytes
  wire [15:0] w = prog(k[6:1]);
  reg  [8:0]  cmd;
  always @* begin
    if      (step == 8'd0)   cmd = 9'h003;             // 03 00: stop
    else if (step == 8'd1)   cmd = 9'h000;
    else if (step == 8'd2)   cmd = END;
    else if (step == 8'd3)   cmd = 9'h001;             // 01 + 64 words: load
    else if (step <= 8'd131) cmd = {1'b0, k[0] ? w[7:0] : w[15:8]};
    else if (step == 8'd132) cmd = END;
    else if (step == 8'd133) cmd = 9'h002;             // 02 00 1F: divider 31
    else if (step == 8'd134) cmd = 9'h000;
    else if (step == 8'd135) cmd = 9'h01F;
    else if (step == 8'd136) cmd = END;
    else if (step == 8'd137) cmd = 9'h003;             // 03 01: run
    else if (step == 8'd138) cmd = 9'h001;
    else if (step == LAST)   cmd = END;
    else if (step == 8'd140) cmd = 9'h004;             // 04 n: a byte for pull, forever
    else if (step == 8'd141) cmd = {1'b0, count};
    else                     cmd = END;
  end

  // ---- SPI mode 0 controller: 5 clocks per half bit (5 MHz), the loader's limit ----
  reg [3:0] t = 4'd0;                                  // clocks into this half bit
  reg [3:0] half = 4'd0;                               // 0..15: half bits of the current byte
  reg [1:0] st = 2'd0;                                 // 0 next step, 1 shift a byte, 2 gap after CS
  always @(posedge clk) begin
    if (!rst_n) begin
      step <= 8'd0; st <= 2'd0; t <= 4'd0; sck <= 1'b0; cs_n <= 1'b1; count <= 8'd0;
    end else if (t != 4'd0) t <= t - 4'd1;             // waiting out a half bit
    else case (st)
      2'd0: if (cmd[8]) begin                          // end of transfer: CS high, wait, next step
              cs_n <= 1'b1; sck <= 1'b0; t <= 4'd9; st <= 2'd2;
            end else if (step == 8'd140 && tx_full) begin
              t <= 4'd9;                               // the last byte is not taken yet: wait
            end else begin
              cs_n <= 1'b0; half <= 4'd0; copi <= cmd[7]; t <= 4'd4; st <= 2'd1;
            end
      2'd1: begin                                      // even half: SCK low; odd half: SCK high
              sck  <= ~half[0];
              half <= half + 4'd1;
              if (half[0]) copi <= cmd[3'd6 - half[3:1]];
              t <= 4'd4;
              if (half == 4'd15) begin st <= 2'd0; sck <= 1'b0; step <= step + 8'd1; end
            end
      default: begin                                   // after a transfer
              st <= 2'd0;
              if (step == LAST + 8'd3) begin step <= 8'd140; count <= count + 8'd1; end
              else step <= step + 8'd1;
            end
    endcase
  end
endmodule
`default_nettype wire
