/*
 * Copyright (c) 2026 Youssef Nassar
 * SPDX-License-Identifier: Apache-2.0
 */

// Chip top: the TE-16 engine on the Tiny Tapeout pins, with a TEMPORARY loader (task Y-04).
// The real host link is decision D-02; this one only has to load programs, set the divider,
// start and stop, and move bytes, so the chip build keeps every part of the engine.
//
// Pins
//   uio[7:0]  the engine's 8 pins (drive, let go, read back)
//   ui[0]     host SCK   \
//   ui[1]     host COPI   } SPI mode 0, host is the controller. SCK at most clk/10 (5 MHz)
//   ui[2]     host CS_N  /
//   uo[0]     host CIPO: during any transfer, shifts out the received byte (msb first)
//   uo[1]     tx_full: the byte from the host is still waiting for pull. Do not send another
//   uo[2]     rx_full: the engine pushed a byte; read it with command 5
//   uo[3]     run
//
// Transfers (CS_N low, first byte = command, CS_N high ends it)
//   01 hi lo hi lo ...   load program words to slots 0, 1, 2, ... (stop the engine first)
//   02 hi lo             divider
//   03 b                 run = bit 0 of b
//   04 b                 byte for pull
//   05 xx                read the received byte on CIPO during xx; clears rx_full
// A pushed byte is dropped while rx_full is high (push never waits).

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

  // ---- every outside input goes through pin cleaning first ----
  wire       rst_s;
  wire [2:0] host;              // {cs_n, copi, sck}
  wire [7:0] pin_in;
  pin_sync #(.W(1)) u_rst_sync  (.clk(clk), .pin_raw(rst_n),      .pin_clean(rst_s));
  pin_sync #(.W(3)) u_host_sync (.clk(clk), .pin_raw(ui_in[2:0]), .pin_clean(host));
  pin_sync #(.W(8)) u_pin_sync  (.clk(clk), .pin_raw(uio_in),     .pin_clean(pin_in));

  wire sck = host[0], copi = host[1], cs_n = host[2];
  reg  sck_d;
  always @(posedge clk) sck_d <= sck;
  wire sck_rise = !cs_n && sck && !sck_d;
  wire sck_fall = !cs_n && !sck && sck_d;

  // ---- temporary loader ----
  reg  [2:0]  bitcnt;           // bits of the current byte received so far
  reg  [6:0]  shift;
  reg         first;            // next byte is the command
  reg  [2:0]  cmd;
  reg         lo;               // 01 and 02: next byte is the low half
  reg  [7:0]  hi;
  reg  [5:0]  addr;             // slot the next program word goes to
  reg         prog_we;          // high for one clock after a word's low byte arrives
  reg  [15:0] prog_data;
  reg  [15:0] div;
  reg         run;
  reg  [7:0]  tx_buf, rx_buf;
  reg         tx_full, rx_full, cipo;

  wire        got  = sck_rise && bitcnt == 3'd7;
  wire [7:0]  byte_in = {shift, copi};

  wire        tx_pop, rx_push;
  wire [7:0]  rx_data;

  always @(posedge clk) begin
    prog_we <= 1'b0;
    if (!rst_s) begin
      bitcnt <= 3'd0; shift <= 7'd0; first <= 1'b1; cmd <= 3'd0; lo <= 1'b0; hi <= 8'd0;
      addr <= 6'd0; prog_data <= 16'd0; div <= 16'd0; run <= 1'b0;
      tx_buf <= 8'd0; rx_buf <= 8'd0; tx_full <= 1'b0; rx_full <= 1'b0; cipo <= 1'b0;
    end else begin
      if (prog_we) addr <= addr + 6'd1;                // the word went to addr this clock
      if (tx_pop) tx_full <= 1'b0;
      if (rx_push && !rx_full) begin rx_buf <= rx_data; rx_full <= 1'b1; end

      if (cs_n) begin                                  // between transfers
        bitcnt <= 3'd0; first <= 1'b1; lo <= 1'b0; addr <= 6'd0;
        cipo   <= rx_buf[7];
      end else begin
        if (sck_fall) cipo <= rx_buf[~bitcnt];         // mode 0: change while SCK is low
        if (sck_rise) begin
          bitcnt <= bitcnt + 3'd1;
          shift  <= byte_in[6:0];
        end
        if (got) begin
          first <= 1'b0;
          if (first) cmd <= byte_in[2:0];
          else case (cmd)
            3'd1: if (!lo) begin hi <= byte_in; lo <= 1'b1; end
                  else begin prog_data <= {hi, byte_in}; prog_we <= 1'b1; lo <= 1'b0; end
            3'd2: if (!lo) begin hi <= byte_in; lo <= 1'b1; end
                  else begin div <= {hi, byte_in}; lo <= 1'b0; end
            3'd3: run <= byte_in[0];
            3'd4: begin tx_buf <= byte_in; tx_full <= 1'b1; end
            3'd5: rx_full <= 1'b0;
            default: ;
          endcase
        end
      end
    end
  end

  // ---- the engine ----
  wire [7:0] pin_out, pin_oe;
  te16_core u_core (
      .clk(clk), .rst_n(rst_s), .div(div), .run(run),
      .prog_we(prog_we), .prog_addr(addr), .prog_data(prog_data),
      .pin_in(pin_in), .pin_out(pin_out), .pin_oe(pin_oe),
      .tx_valid(tx_full), .tx_data(tx_buf), .tx_pop(tx_pop),
      .rx_push(rx_push), .rx_data(rx_data)
  );

  assign uio_out = pin_out;
  assign uio_oe  = pin_oe;
  assign uo_out  = {4'b0, run, rx_full, tx_full, cipo};

  wire _unused = &{ena, ui_in[7:3], 1'b0};

endmodule
