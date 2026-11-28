// Pin cleaning (docs/isa.md section 6): two flip-flops in a row on each outside input.
//
// Why: an outside signal can change at any moment, including exactly at a clock edge. A
// flip-flop that samples a changing signal can be left undecided ("metastable") for a short
// while. If the engine's logic read that undecided value, different parts of it could see
// different values in the same clock. The first flip-flop (meta) may go undecided; it then has
// a whole clock to settle before the second one (pin_clean) copies it. The engine only ever
// sees pin_clean.
//
// Cost: 2 clocks of delay on every input, and 2 flip-flops per bit. No reset: the value
// flushes through within 2 clocks anyway. W = how many bits (1 for reset, 3 for the host SPI
// pins, 8 for the engine's pins in src/project.v).
`default_nettype none
module pin_sync #(parameter W = 8) (
    input  wire         clk,
    input  wire [W-1:0] pin_raw,     // straight from the chip pins
    output reg  [W-1:0] pin_clean    // the same, 2 clocks later, safe to use
);
  reg [W-1:0] meta;                  // first stage: may be undecided for a moment
  always @(posedge clk) begin
    meta      <= pin_raw;
    pin_clean <= meta;
  end
endmodule
`default_nettype wire
