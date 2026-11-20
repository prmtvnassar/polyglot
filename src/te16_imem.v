// TE-16 program memory: 64 words x 16 bits, built from flip-flops.
// One clocked write port for loading. One read port with no clock delay: the engine reads
// mem[pc] and acts on it in the same clock. A denser replacement (latches, SRAM macro) must
// keep these ports, and if its read is clocked the engine needs an extra fetch stage.
`default_nettype none
module te16_imem (
    input  wire        clk,
    input  wire        we,
    input  wire [5:0]  waddr,
    input  wire [15:0] wdata,
    input  wire [5:0]  raddr,
    output wire [15:0] rdata
);
  reg [15:0] mem [0:63];
  always @(posedge clk) if (we) mem[waddr] <= wdata;
  assign rdata = mem[raddr];
endmodule
`default_nettype wire
