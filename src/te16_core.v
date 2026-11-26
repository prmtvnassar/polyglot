// =====================================================================================
// TE-16 engine. The instruction set is in docs/isa.md.
//
// What this file does, in one paragraph:
//   A small processor that runs a program of up to 64 instructions, one at a time.
//   It moves pins up and down and reads them, which is how it speaks UART, SPI and I2C.
//   It does not run every clock. A "tick" comes once every `div` clocks, and the
//   engine only does something on a tick. That way one program can run fast or slow.
//   Each instruction takes 1 tick, plus as many extra "delay" ticks as it asks for.
//
// One instruction is 16 bits wide, split into three fields:
//   bits 15-13  op      which instruction (8 kinds, listed in OP_... below)
//   bits 12-8   delay   extra ticks to wait after this instruction (0 to 31)
//   bits 7-0    arg     details; their meaning depends on the op
//
// Program memory (the 64 instructions) is in its own file, te16_imem.v.
//
// Verilog basics used in this file:
//   wire           a name for a value worked out from other values. No memory; it
//                  changes the moment its inputs change, like a formula in a spreadsheet.
//   reg            a value that can be stored. Inside `always @(posedge clk)` it becomes a
//                  flip-flop: it takes its new value only at the rising edge of the clock.
//   always @*      "recompute whenever an input changes". Pure logic, nothing stored,
//                  even though the target is declared as `reg`.
//   a <= b         "at this clock edge, a becomes b". All <= in one block happen together,
//                  using the values from before the edge. Order between lines does not
//                  matter, except that a later <= to the same name wins.
//   [7:0]          8 bits numbered 7 (most significant) down to 0. x[3] is one bit,
//                  x[2:0] is the lowest three bits.
//   8'd5           a number: 8 bits wide, written in decimal, value 5. 1'b1 is one bit = 1.
//   {a, b}         glue bits together. {osr[6:0], 1'b0} is osr moved left by one place.
//   c ? a : b      if c then a else b.
// =====================================================================================

// Make a typo in a name an error. Without this, Verilog silently invents a new 1-bit wire.
`default_nettype none

module te16_core (
    input  wire        clk,        // the chip clock; every flip-flop here updates on its rising edge
    input  wire        rst_n,      // reset, active when 0 ("_n" means active low). Acts on a clock
                                   // edge (synchronous). Clears everything except program memory
    input  wire [15:0] div,        // speed: one tick every `div` clocks (0 behaves like 1)
    input  wire        run,        // 1 = run the program. 0 = hold still, so the host can load it

    // Writing the program. When prog_we is 1, prog_data is stored at slot prog_addr.
    input  wire        prog_we,    // write enable
    input  wire [5:0]  prog_addr,  // which of the 64 slots (6 bits count 0 to 63)
    input  wire [15:0] prog_data,  // the instruction to store

    // The 8 pins.
    input  wire [7:0]  pin_in,     // what each pin reads now. Already cleaned by pin_sync.v
    output reg  [7:0]  pin_out,    // the level each pin would drive
    output reg  [7:0]  pin_oe,     // "output enable": 1 = drive pin_out onto the pin,
                                   // 0 = let go, so someone else (or a pull-up resistor) sets it

    // Bytes from the host to the engine (used by `pull`).
    input  wire        tx_valid,   // 1 = the host has a byte waiting
    input  wire [7:0]  tx_data,    // that byte
    output wire        tx_pop,     // 1 for exactly one clock when pull takes the byte;
                                   // the host then moves on to its next byte

    // Bytes from the engine to the host (used by `push`).
    output wire        rx_push,    // 1 for exactly one clock when push hands over a byte
    output wire [7:0]  rx_data     // the byte (only meaningful while rx_push is 1)
);

  // Names for the 8 op codes, so the code below says OP_WAIT instead of 3'd1.
  // localparam is a constant; it costs no hardware.
  localparam OP_JMP = 3'd0, OP_WAIT = 3'd1, OP_SET = 3'd2, OP_OUT = 3'd3,
             OP_IN  = 3'd4, OP_LD   = 3'd5, OP_FIFO = 3'd6, OP_HALT = 3'd7;

  // ---------------------------------------------------------------------------------
  // The engine's registers: everything it remembers from one tick to the next.
  // ---------------------------------------------------------------------------------
  reg  [5:0]  pc;              // program counter: which of the 64 slots runs next
  reg  [4:0]  dly;             // delay ticks still to wait before the next instruction
  reg  [6:0]  x, y;            // two loop counters. 7 bits: ld only loads 0 to 127, and
                               // jmp never counts them below 0, so an 8th bit would always be 0
  reg  [7:0]  osr, isr;        // osr: "output shift register", the byte being sent, bit by bit.
                               // isr: "input shift register", the byte being received
  reg         b;               // the last bit `in` read; `jmp b` tests it
  wire [15:0] w;               // the instruction at slot pc, read from program memory

  // Program memory. This is an "instance": one copy of the te16_imem module, named u_imem,
  // with its connections listed as .its_name(our_name).
  // Writing uses the clock; reading does not, so w always shows memory[pc] in the same clock.
  te16_imem u_imem (.clk(clk), .we(prog_we), .waddr(prog_addr), .wdata(prog_data),
                    .raddr(pc), .rdata(w));

`ifdef __ICARUS__
  // Only compiled when the simulator is Icarus Verilog (iverilog), which defines __ICARUS__.
  // The testbench reads the program as dut.mem[i]. Since memory moved into u_imem, that name
  // no longer exists here, so this makes 64 wires that copy each slot out of u_imem.
  // `generate for` writes out 64 copies of the assign line; it is not a loop that runs.
  // The chip build never sees this, so it costs nothing on the chip.
  wire [15:0] mem [0:63];
  genvar gi;
  generate for (gi = 0; gi < 64; gi = gi + 1) begin : g_mem
    assign mem[gi] = u_imem.mem[gi];
  end endgenerate
`endif

  // ---------------------------------------------------------------------------------
  // The tick: slow the clock down by `div`.
  // divcnt counts clocks 0, 1, 2, ... When the next count would reach div, `tick` is 1 for
  // that one clock and the count starts again at 0.
  // Example, div = 3: divcnt goes 0, 1, 2, 0, 1, 2 ... and tick is 1 whenever divcnt is 2.
  // div = 0 and div = 1 both give a tick every clock, because divnxt (at least 1) >= div.
  // ---------------------------------------------------------------------------------
  reg  [15:0] divcnt;
  wire [15:0] divnxt = divcnt + 16'd1;   // can never overflow: divcnt never gets past div - 1
  wire tick = run && divnxt >= div;      // no ticks at all while run is 0
  always @(posedge clk)
    if (!rst_n || !run || tick) divcnt <= 16'd0;   // reset, stopped, or tick: start over
    else                        divcnt <= divnxt;  // otherwise count up by one

  // ---------------------------------------------------------------------------------
  // Decoding: cut the instruction w into named pieces. These are only wires (no hardware
  // beyond the wiring itself); each name just points at some bits of w.
  // Not every name means something for every op. The case statement below only uses the
  // ones that belong to the current op.
  // ---------------------------------------------------------------------------------
  wire [2:0] op      = w[15:13];
  wire [7:0] arg     = w[7:0];
  wire [2:0] pin     = arg[2:0];        // which pin, 0 to 7 (same place in every op that has one)
  wire       level   = arg[3];          // wait: the level to wait for.
                                        // in/out: bit order, 1 = most significant bit first
  wire       od      = arg[4];          // out: 1 = open drain (for I2C; see OP_OUT below)
  wire [1:0] setmode = arg[4:3];        // set: 0 drive low, 1 drive high, 2 let go, 3 do nothing
  wire [1:0] cond    = arg[7:6];        // jmp: when to jump. 0 always, 1 if x is not 0 (then x
                                        // goes down by 1), 2 the same with y, 3 if b is 1
  wire       is_push = arg[0];          // fifo: 0 = pull (byte from host), 1 = push (byte to host)
  wire       pin_now = pin_in[pin];     // the current level of the pin this instruction names
  wire       out_bit = level ? osr[7] : osr[0];   // out: the bit to send next, from the top end
                                                  // of osr or the bottom end

  // Does a jmp jump? Worked out from cond. `always @*` means pure logic, nothing stored.
  // Note this is computed for every instruction, but only OP_JMP below looks at it.
  reg jump;
  always @* case (cond)
    2'd0:    jump = 1'b1;            // jmp label        : always
    2'd1:    jump = x != 7'd0;       // jmp x--, label   : while x has not reached 0
    2'd2:    jump = y != 7'd0;       // jmp y--, label   : the same with y
    default: jump = b;               // jmp b, label     : if the last bit read was 1
  endcase

  // ---------------------------------------------------------------------------------
  // Stall: the instruction cannot finish yet. It is tried again on every tick, and while
  // it stalls nothing changes (pc stays, no registers move).
  //   wait  stalls until its pin reads the wanted level
  //   pull  stalls until the host has a byte (tx_valid = 1)
  //   halt  stalls forever (until reset); that is how a program stops
  // push never stalls: if the host is not ready, the byte is lost.
  // ---------------------------------------------------------------------------------
  wire stall = (op == OP_WAIT && pin_now != level)
            || (op == OP_FIFO && !is_push && !tx_valid)
            || (op == OP_HALT);

  // exec = 1 on the exact clock where the current instruction actually takes effect:
  // it is a tick, no delay is left over from the last instruction, and it is not stalled.
  // rst_n is in here too: if run is held at 1 during reset, a pull or push must not send
  // tx_pop or rx_push to the host while the engine is still being reset.
  wire exec  = rst_n && tick && dly == 5'd0 && !stall;

  // Signals to the host. Each is 1 for only one clock, because exec is.
  assign tx_pop  = exec && op == OP_FIFO && !is_push;   // pull took tx_data
  assign rx_push = exec && op == OP_FIFO &&  is_push;   // push is handing over rx_data
  assign rx_data = isr;                                 // the byte push sends is simply isr

  // ---------------------------------------------------------------------------------
  // The main block: what changes at each rising clock edge.
  // Three cases, checked in order; only the first that is true happens:
  //   1. reset          clear every register
  //   2. delay left     count the delay down by one tick; nothing else moves
  //   3. exec           carry out the instruction
  // If none is true (no tick, or a stall), every register keeps its value. In Verilog a
  // flip-flop that is not assigned simply holds; no "else keep" line is needed.
  // ---------------------------------------------------------------------------------
  always @(posedge clk) begin
    if (!rst_n) begin
      pc <= 6'd0; dly <= 5'd0; x <= 7'd0; y <= 7'd0; osr <= 8'd0; isr <= 8'd0; b <= 1'b0;
      pin_out <= 8'd0; pin_oe <= 8'd0;                 // all pins let go after reset
    end else if (tick && dly != 5'd0) begin
      dly <= dly - 5'd1;                               // holding: nothing else moves
    end else if (exec) begin
      // Two things every instruction does. The case below can override pc (jmp).
      dly <= w[12:8];                                  // load this instruction's delay; it is
                                                       // counted down on the ticks after this one
      pc  <= pc + 6'd1;                                // go to the next slot; wraps 63 -> 0
                                                       // because pc has only 6 bits

      case (op)
        // jmp: if the condition holds, go to slot arg[5:0] instead of the next one.
        // This later `pc <=` wins over the `pc <= pc + 1` above.
        OP_JMP: if (jump) begin
          pc <= arg[5:0];
          if (cond == 2'd1) x <= x - 7'd1;             // counters only drop when the jump is taken,
          if (cond == 2'd2) y <= y - 7'd1;             // so they stop at 0 and never wrap to 127
        end

        // set: drive one pin low or high, or let it go.
        // setmode bit 1 = 1 means "let go" (oe = 0). Otherwise drive, and bit 0 is the level.
        // Mode 3 does nothing at all.
        OP_SET: if (setmode != 2'd3) begin
          pin_oe[pin] <= !setmode[1];
          if (!setmode[1]) pin_out[pin] <= setmode[0];
        end

        // out: send the next bit of osr on a pin, then shift osr one place so the bit
        // after it is ready. msb first shifts left (bit 6 moves to bit 7); lsb first
        // shifts right. A 0 fills the empty end.
        OP_OUT: begin
          osr <= level ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};
          // Normal (od = 0): drive the pin, high or low, with the bit.
          // Open drain (od = 1), used by I2C: a 0 drives the pin low; a 1 lets go, and the
          // pull-up resistor on the board makes it read high. The engine never drives high,
          // so two devices on the same wire can never fight (one high, one low).
          pin_out[pin] <= !od && out_bit;              // open drain only ever drives a 0
          pin_oe[pin]  <= !od || !out_bit;             // drive, unless open drain and bit = 1
        end

        // in: read a pin into isr. msb first: shift left and put the new bit at the bottom,
        // so after 8 reads the first bit read is at the top. lsb first: shift right and put
        // the new bit at the top, so the first bit read ends up at the bottom.
        // The bit is also kept in b, for `jmp b` (I2C uses it to see if a target said yes).
        OP_IN: begin
          isr <= level ? {isr[6:0], pin_now} : {pin_now, isr[7:1]};
          b   <= pin_now;
        end

        // ld: load a counter with a number 0 to 127. arg bit 7 picks the counter: 1 = y, 0 = x.
        OP_LD:   if (arg[7]) y <= arg[6:0]; else x <= arg[6:0];

        // fifo: push hands isr to the host (rx_push and rx_data above do the handing over)
        // and clears isr for the next byte. pull copies the host's byte into osr; whatever
        // bits were left in osr are lost.
        OP_FIFO: if (is_push) isr <= 8'd0; else osr <= tx_data;

        // wait: nothing to do. Once its pin has the right level it stops stalling, so
        // reaching here means it is done; pc and dly were already updated above.
        // halt never gets here: it stalls forever, so exec is never 1 for it.
        default: ;
      endcase
    end
  end
endmodule

// Put Verilog's default back, so other files compiled after this one behave normally.
`default_nettype wire
