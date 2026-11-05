/*
 * Copyright (c) 2026 Youssef Nassar
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_prmtvnassar_protocol_emulator (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  // Reference design: ui = byte, uio[0] = synchronous send request.
  // ena prevents new requests; an accepted frame always finishes normally.
  wire tx;
  wire busy;
  uart_tx #(.CLKS_PER_BIT(434)) transmitter (
      .clk(clk), .rst_n(rst_n), .send(ena && uio_in[0]),
      .data(ui_in), .tx(tx), .busy(busy)
  );

  assign uo_out  = {6'b0, busy, tx};
  assign uio_out = 0;
  assign uio_oe  = 0;

  // List all unused inputs to prevent warnings
  wire _unused = &{uio_in[7:1], 1'b0};

endmodule
