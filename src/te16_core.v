// TE-16 engine, instruction set v1 (docs/isa.md sections 4 and 11). One instruction per tick.
`default_nettype none
module te16_core (
    input  wire        clk, rst_n, run,
    input  wire [15:0] div,               // one tick every div clocks (0 acts as 1)
    input  wire        prog_we,
    input  wire [5:0]  prog_addr,
    input  wire [15:0] prog_data,
    input  wire [7:0]  pin_in,
    output reg  [7:0]  pin_out, pin_oe,
    input  wire        tx_valid,
    input  wire [7:0]  tx_data,
    output wire        tx_pop,
    output wire        rx_push,
    output wire [7:0]  rx_data
);
  reg [15:0] mem [0:63];
  reg [15:0] divcnt;
  reg [5:0]  pc, pt;                       // pt: ticks to the next bit-clock edge
  reg [4:0]  dly, wc, bp;                  // wc: ticks a timed wait has waited; bp: bit period
  reg [7:0]  x, y, osr, isr;
  reg [3:0]  ocnt;                         // bits left to send
  reg [2:0]  icnt, ones, crem, spin, mpin; // crem: CRC bytes left to send
  reg [1:0]  mode, ep, crcm;               // mode: 0 plain, 1 NRZI, 2 Manchester, 3 NRZI hunting SYNC
  reg [31:0] crc;
  reg        b, lvl, prev, fed, sen, sod, mpend, mpair;
  integer    i;

  always @(posedge clk) if (prog_we) mem[prog_addr] <= prog_data;

  wire tick = run && divcnt[15:1] == 15'd0;
  always @(posedge clk) divcnt <= (!run || tick) ? div : divcnt - 16'd1;

  wire [15:0] w    = mem[pc];
  wire [2:0]  op   = w[15:13];
  wire [3:0]  sub  = w[11:8];
  wire [7:0]  a    = w[7:0];
  wire        sv   = w[12];                // side-set value
  wire [4:0]  d    = sen ? {1'b0, w[11:8]} : w[12:8];
  wire [2:0]  pin  = a[2:0], pin1 = pin + 3'd1;
  wire        inb  = pin_in[pin];
  wire JMP = op == 3'd0, WAIT = op == 3'd1, SET = op == 3'd2, OUT = op == 3'd3,
       IN  = op == 3'd4, FIFO = op == 3'd6, CTL = op == 3'd7, EOP = CTL && sub == 4'd8;

  wire       ex    = tick && dly == 5'd0;
  wire       gate  = (OUT || IN) && bp != 5'd0 && pt != 6'd0;  // out/in wait for the bit clock
  wire       nrzi  = mode[0];
  wire [5:0] bpm1  = {1'b0, bp} - 6'd1;
  wire [5:0] half1 = {2'b0, bp[4:1] - {3'd0, bp[4:1] != 4'd0}};

  // jmp [7:6] 0 always, 1 x--, 2 y--, 3 b  [5:0] address
  wire take = a[7] ? (a[6] ? b : y != 8'd0) : (!a[6] || x != 8'd0);
  // wait [5] change [4] timed [3] level [2:0] pin
  wire wok  = inb == (a[5] ? ~lvl : a[3]);
  wire wend = wok || (a[4] && wc == d);
  // out [7] rep [6] crc [5] pair [4] open drain [3] msb [2:0] pin
  wire stuff = nrzi && ones == 3'd6;       // NRZI: a 0 is owed after six 1s
  wire obit  = a[3] ? osr[7] : osr[0];
  wire ob    = obit && !stuff;
  wire od    = a[4] && mode == 2'd0;
  wire oval  = nrzi ? lvl ~^ ob : mode[1] ? ~obit : obit && !a[4];
  // in [5] rep [4] crc [3] msb [2:0] pin
  wire       se0   = nrzi && !inb && !pin_in[pin1];
  wire       ibit  = nrzi ? inb == lvl : inb;
  wire       idata = !nrzi || !(se0 || mode[1] || ones == 3'd6);
  wire       ifull = idata && icnt == 3'd7;
  wire [7:0] isr_sh = a[3] ? {isr[6:0], ibit} : {ibit, isr[7:1]};
  wire       estuf = ep == 2'd0 && stuff;

  wire stall = gate || (WAIT && !wend) || (FIFO && !a[0] && !a[3] && !tx_valid)
            || (EOP && !(pt == 6'd0 && ep[1]));
  wire hold  = OUT ? stuff || (a[7] && ocnt[3:1] != 3'd0) : IN && a[5] && !(se0 || ifull);
  wire [4:0] post = (CTL || (WAIT && a[4])) ? 5'd0 : d;

  // pin writes: pin, pin+1 (pair, both, eop), then the side-set pin
  wire epin = EOP && pt == 6'd0;
  wire wa   = SET || (OUT && !gate) || epin;
  wire wb   = (SET && a[5]) || (OUT && !gate && a[5] && !od) || epin;
  wire ea   = SET ? !a[4] : OUT ? !(od && obit) : !ep[1];
  wire eb   = SET ? !a[4] : OUT || !ep[1];
  wire va   = SET ? a[3] : OUT ? oval : estuf ? ~lvl : ep[0];
  wire vb   = SET ? a[3] : OUT ? ~oval : estuf && lvl;
  wire keep = !OUT && !ea;                 // letting go leaves pin_out alone
  wire       sset = CTL && sub == 4'd10;
  wire [2:0] sp   = sset ? a[2:0] : spin;
  wire       so   = sset ? a[3] : sod;

  // CRC: reflected, shifts right. 1 CRC-5/USB, 2 CRC-16/USB, 3 CRC-32
  wire        cfeed = crcm != 2'd0 && !gate && (OUT ? !stuff && a[6] : IN && idata && a[4]);
  wire [31:0] poly  = crcm[1] ? (crcm[0] ? 32'hEDB88320 : 32'h0000A001) : 32'h00000014;
  wire [15:0] res   = crcm[1] ? (crcm[0] ? 16'h20E3 : 16'hB001) : 16'h0006;
  wire        crcok = !fed || (crc[15:0] == res && (!crcm[1] || !crcm[0] || crc[31:16] == 16'hDEBB));

  assign tx_pop  = ex && FIFO && !a[0] && tx_valid;
  assign rx_push = ex && ((FIFO && a[0]) || (CTL && sub == 4'd9) || (IN && !gate && nrzi && ifull));
  assign rx_data = CTL ? {7'd0, b} : IN ? isr_sh : isr;

  always @(posedge clk)
    if (!rst_n) begin
      {pc, dly, wc, x, y, osr, isr, b, sen, mode, bp, pt, lvl, ones} <= 0;
      {icnt, ocnt, ep, mpend, crcm, crc, crem, fed} <= 0;
      pin_out <= 8'd0; pin_oe <= 8'd0; prev <= 1'b1;
    end else if (tick) begin
      if (pt != 6'd0) pt <= pt - 6'd1;
      if (mpend && pt == {2'b0, bp[4:1]}) begin   // Manchester: change in the middle of the bit
        for (i = 0; i < 8; i = i + 1)
          if (mpin == i[2:0] || (mpair && mpin + 3'd1 == i[2:0])) pin_out[i] <= ~pin_out[i];
        mpend <= 1'b0;
      end
      if (dly != 5'd0) dly <= dly - 5'd1;
      else begin
        if (IN) prev <= inb;
        if (gate) begin
          if (IN && inb != prev) pt <= half1;        // an edge re-centres the sampling
        end else case (op)
          3'd0: if (take) begin
            if (a[7:6] == 2'd1) x <= x - 8'd1;
            if (a[7:6] == 2'd2) y <= y - 8'd1;
          end
          3'd1: begin
            if (a[4]) begin if (wend) b <= wok; else wc <= wc + 5'd1; end
            if (wok && a[5] && bp != 5'd0) pt <= half1;
          end
          3'd3: begin
            if (nrzi) begin lvl <= oval; ones <= ob ? ones + 3'd1 : 3'd0; end
            if (!stuff) begin
              osr <= a[3] ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};
              if (ocnt != 4'd0) ocnt <= ocnt - 4'd1;
            end
            if (mode == 2'd2) begin mpend <= 1'b1; mpin <= pin; mpair <= a[5]; end
            if (bp != 5'd0) pt <= bpm1;
          end
          3'd4: begin
            lvl <= inb;
            b   <= nrzi ? se0 : inb;
            if (idata) begin isr <= nrzi && ifull ? 8'd0 : isr_sh; icnt <= icnt + 3'd1; end
            if (nrzi && !se0) ones <= idata && ibit ? ones + 3'd1 : 3'd0;
            if (mode == 2'd3 && !se0 && ibit) mode <= 2'd1;
            if (bp != 5'd0) pt <= bpm1;
          end
          // ld [7] x or y [6:0] value
          3'd5: if (a[7]) y <= {1'b0, a[6:0]}; else x <= {1'b0, a[6:0]};
          // pull/push [3] nowait [2:1] 0 osr, 1 x, 2 y [0] push
          3'd6: if (a[0]) begin isr <= 8'd0; icnt <= 3'd0; end
          else begin
            if (a[3]) b <= tx_valid;
            if (tx_valid) case (a[2:1])
              2'd1: x <= tx_data;
              2'd2: y <= tx_data;
              default: begin osr <= tx_data; ocnt <= 4'd8; end
            endcase
          end
          // ctl [11:8] sub-operation [7:0] operand
          3'd7: case (sub)
            4'd0: begin osr <= a; ocnt <= 4'd8; end
            4'd1: x <= a;
            4'd2: y <= a;
            4'd3: begin
              crcm <= a[1:0]; fed <= 1'b0;
              crc  <= {{16{a[1] & a[0]}}, {11{a[1]}}, {5{a[1] | a[0]}}};
              crem <= {a[1] & a[0], a[1] & !a[0], !a[1] & a[0]};
            end
            4'd4: b <= crcok;
            4'd5: begin
              osr <= ~crc[7:0]; crc <= crc >> 8;
              ocnt <= crem == 3'd0 ? 4'd0 : crcm == 2'd1 ? 4'd5 : 4'd8;
              if (crem != 3'd0) crem <= crem - 3'd1;
            end
            4'd6: begin mode <= a[1:0]; lvl <= a[2]; bp <= a[7:3]; ones <= 3'd0; icnt <= 3'd0; end
            4'd7: ocnt <= a[3:0];
            4'd8: if (pt == 6'd0) begin                // eop: owed 0, SE0 for 2 bits, J, let go
              if (estuf) begin lvl <= ~lvl; ones <= 3'd0; pt <= bpm1; end
              else if (ep == 2'd0) begin ep <= 2'd1; pt <= {bpm1[4:0], 1'b1}; end   // 2 bits
              else if (ep == 2'd1) begin ep <= 2'd2; pt <= bpm1; end
              else begin ep <= 2'd0; lvl <= 1'b1; end
            end
            4'd10: begin sen <= a[4]; sod <= a[3]; spin <= a[2:0]; end
            default: ;
          endcase
          default: ;                                   // set: pins only
        endcase
        if (cfeed) begin crc <= (crc >> 1) ^ (crc[0] ^ (OUT ? obit : ibit) ? poly : 32'd0); fed <= 1'b1; end
        for (i = 0; i < 8; i = i + 1) begin
          if (wa && pin  == i[2:0]) begin pin_oe[i] <= ea; if (!keep) pin_out[i] <= va; end
          if (wb && pin1 == i[2:0]) begin pin_oe[i] <= eb; if (!keep) pin_out[i] <= vb; end
          if (sen && sp  == i[2:0]) begin pin_oe[i] <= !(so && sv); pin_out[i] <= sv && !so; end
        end
        if (!stall) begin
          dly <= post; wc <= 5'd0;
          if (!hold) pc <= JMP && take ? a[5:0] : pc + 6'd1;
        end
      end
    end
endmodule
`default_nettype wire
