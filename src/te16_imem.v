// TE-16 program memory: 64 words x 16 bits. Clocked write; the read has no clock delay
// (the engine acts on mem[pc] in the same clock). Chip: flip-flops. FPGA: block RAM.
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
