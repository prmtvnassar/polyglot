// TE-16 program memory: 64 slots of 16 bits (one instruction each) = 1,024 bits.
//
// Write: on a clock edge with we = 1, slot waddr gets wdata. Only the host's loader writes,
//   while the engine is stopped.
// Read: no clock. rdata is always the word at slot raddr (the engine's pc), so the engine
//   can act on an instruction in the same clock it reaches it.
//
// Built from: flip-flops on the chip (the largest single part of the design), block RAM on
// the FPGA. Being its own module, yosys reports its size separately from the engine's.
`default_nettype none
module te16_imem (
    input  wire        clk,
    input  wire        we,      // write enable
    input  wire [5:0]  waddr,   // slot to write (0-63)
    input  wire [15:0] wdata,   // word to write
    input  wire [5:0]  raddr,   // slot to read (0-63)
    output wire [15:0] rdata    // the word in slot raddr
);
  reg [15:0] mem [0:63];
  always @(posedge clk) if (we) mem[waddr] <= wdata;
  assign rdata = mem[raddr];
endmodule
`default_nettype wire
