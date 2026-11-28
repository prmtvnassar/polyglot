/*
 * Copyright (c) 2026 Youssef Nassar
 * SPDX-License-Identifier: Apache-2.0
 */

// =====================================================================================
// Chip top: the polyglot_core engine on the Tiny Tapeout pins, plus a TEMPORARY loader (task Y-04)
// =====================================================================================
//
// WHY A TEMPORARY LOADER
//   The real host link (how a computer talks to the chip) is still decision D-02. Until then
//   this small SPI receiver does the minimum: load programs, set the divider, start and stop
//   the engine, and move one byte each way. It also matters for the chip build: synthesis
//   deletes any logic that no pin can reach, so without a loader the build would throw most of
//   the engine away.
//
// PINS
//   uio[7:0]  the engine's 8 pins (drive, let go, read back)
//   ui[0]     host SCK   \
//   ui[1]     host COPI   } SPI mode 0; the host is the controller. SCK at most clk/10 (6 MHz),
//   ui[2]     host CS_N  /  because this chip samples SCK with its own clock (see below)
//   uo[0]     host CIPO: during a transfer, the byte the engine last pushed, highest bit first
//   uo[1]     tx_full: the byte from the host is still waiting for pull. Do not send another
//   uo[2]     rx_full: the engine pushed a byte; read it with command 05
//   uo[3]     run
//
// TRANSFERS  (CS_N low, first byte = command, CS_N high ends the transfer)
//   01 hi lo hi lo ...   load program words into slots 0, 1, 2, ... (stop the engine first)
//   02 hi lo             set the divider
//   03 b                 run = bit 0 of b
//   04 b                 a byte for pull
//   05 xx                read the pushed byte on CIPO while sending any byte xx; clears rx_full
// A pushed byte is dropped while rx_full is high (push never waits).
//
// HOW SPI IS RECEIVED HERE
//   SPI mode 0: the host changes COPI while SCK is low and this chip reads it when SCK rises.
//   The chip does not use SCK as a clock. It samples SCK with its own 60 MHz clock and spots
//   the edges by comparing SCK now with SCK one clock ago (sck_d). That keeps the whole chip on
//   one clock, which is simpler and safer, at the price of SCK having to be much slower than
//   the chip clock.
// =====================================================================================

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

  // ---- every outside input goes through pin cleaning first (src/pin_sync.v) ----
  // An input can change at any moment, including right at a clock edge, where a flip-flop
  // may be left undecided for a moment. Two flip-flops in a row give it a whole clock to
  // settle. Reset needs it too.
  wire       rst_s;             // the cleaned reset (active low)
  wire [2:0] host;              // the cleaned {cs_n, copi, sck}
  wire [7:0] pin_in;            // the cleaned engine pins
  pin_sync #(.W(1)) u_rst_sync  (.clk(clk), .pin_raw(rst_n),      .pin_clean(rst_s));
  pin_sync #(.W(3)) u_host_sync (.clk(clk), .pin_raw(ui_in[2:0]), .pin_clean(host));
  pin_sync #(.W(8)) u_pin_sync  (.clk(clk), .pin_raw(uio_in),     .pin_clean(pin_in));

  // ---- SCK edges: SCK now differs from SCK one clock ago ----
  wire sck = host[0], copi = host[1], cs_n = host[2];
  reg  sck_d;                   // SCK one clock ago
  always @(posedge clk) sck_d <= sck;
  wire sck_rise = !cs_n && sck && !sck_d;    // low -> high: read COPI
  wire sck_fall = !cs_n && !sck && sck_d;    // high -> low: put the next bit on CIPO

  // ---- temporary loader: registers ----
  reg  [2:0]  bitcnt;           // bits of the current byte received so far (wraps every 8)
  reg  [6:0]  shift;            // the first 7 bits of the current byte, highest first
  reg         first;            // the next byte is the command
  reg  [2:0]  cmd;              // the command of this transfer
  reg         lo;               // commands 01 and 02: the next byte is the low half of a word
  reg  [7:0]  hi;               //   the high half, kept until the low half arrives
  reg  [5:0]  addr;             // the slot the next program word goes to
  reg  [15:0] div;              // the divider (an input of the engine)
  reg         run;              // the engine runs (an input of the engine)
  reg  [7:0]  tx_buf, rx_buf;   // one byte each way: host -> engine, engine -> host
  reg         tx_full, rx_full; //   and whether each holds a byte
  reg         cipo;             // the bit on CIPO

  // `got`: the 8th bit of a byte arrives on this clock. byte_in is the whole byte: the 7
  // bits so far plus the bit on COPI now.
  wire        got     = sck_rise && bitcnt == 3'd7;
  wire [7:0]  byte_in = {shift, copi};

  // A program word's low byte has arrived: write {hi, byte_in} to slot addr on this clock.
  wire        prog_we   = rst_s && got && !first && cmd == 3'd1 && lo;
  wire [15:0] prog_data = {hi, byte_in};

  wire        tx_pop, rx_push;  // from the engine: pull took tx_buf / push sends rx_data
  wire [7:0]  rx_data;

  // ---- temporary loader: logic ----
  always @(posedge clk) begin
    if (!rst_s) begin
      bitcnt <= 3'd0; first <= 1'b1; lo <= 1'b0; addr <= 6'd0; div <= 16'd0; run <= 1'b0;
      rx_buf <= 8'd0; tx_full <= 1'b0; rx_full <= 1'b0; cipo <= 1'b0;
    end else begin
      // The engine's side of the two byte buffers, at any time.
      if (prog_we) addr <= addr + 6'd1;                    // next word to the next slot
      if (tx_pop) tx_full <= 1'b0;                         // pull took the host's byte
      if (rx_push && !rx_full) begin rx_buf <= rx_data; rx_full <= 1'b1; end  // keep a pushed byte

      if (cs_n) begin
        // Between transfers: get ready for the next one. CIPO already shows the first bit
        // (highest) of rx_buf, because the host reads it on the first rising edge.
        bitcnt <= 3'd0; first <= 1'b1; lo <= 1'b0; addr <= 6'd0;
        cipo   <= rx_buf[7];
      end else begin
        // During a transfer.
        // On a falling edge, show the next bit: after k bits, bit 7 - k (~bitcnt is 7 - bitcnt).
        if (sck_fall) cipo <= rx_buf[~bitcnt];
        // On a rising edge, take in the bit on COPI.
        if (sck_rise) begin
          bitcnt <= bitcnt + 3'd1;
          shift  <= byte_in[6:0];
        end
        // A whole byte has arrived: the first is the command, the rest are its data.
        if (got) begin
          first <= 1'b0;
          if (first) cmd <= byte_in[2:0];
          else case (cmd)
            // 01 program words and 02 the divider both come as pairs: high byte, then low.
            // For 01, prog_we (above) writes the word when the low byte arrives; for 02
            // (cmd[1] = 1) the word goes into div.
            3'd1, 3'd2: begin
              lo <= !lo;
              if (!lo) hi <= byte_in;
              else if (cmd[1]) div <= {hi, byte_in};
            end
            3'd3: run <= byte_in[0];                                  // 03: start or stop
            3'd4: begin tx_buf <= byte_in; tx_full <= 1'b1; end       // 04: a byte for pull
            3'd5: rx_full <= 1'b0;                                    // 05: the host read rx_buf
            default: ;                                                // others: ignored
          endcase
        end
      end
    end
  end

  // ---- the engine ----
  wire [7:0] pin_out, pin_oe;
  polyglot_core u_core (
      .clk(clk), .rst_n(rst_s), .div(div), .run(run),
      .prog_we(prog_we), .prog_addr(addr), .prog_data(prog_data),
      .pin_in(pin_in), .pin_out(pin_out), .pin_oe(pin_oe),
      .tx_valid(tx_full), .tx_data(tx_buf), .tx_pop(tx_pop),
      .rx_push(rx_push), .rx_data(rx_data)
  );

  assign uio_out = pin_out;
  assign uio_oe  = pin_oe;
  assign uo_out  = {4'b0, run, rx_full, tx_full, cipo};

  // Inputs we do not use, gathered here so the lint check does not warn about them.
  wire _unused = &{ena, ui_in[7:3], 1'b0};

endmodule
