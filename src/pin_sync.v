// Pin cleaning (docs/isa.md section 6): two flip-flops in a row on each input.
// An input can change right at a clock edge and leave the first flop undecided for a moment.
// The second flop gives it a full clock to settle, so every part of the engine sees one level.
// Cost: a change reaches the engine 2 clocks later (40 ns at 50 MHz).
// No reset: whatever the flops power up with is flushed 2 clocks after the inputs are steady,
// long before the engine can run (loading alone takes 64 clocks).
// Use it twice in project.v: W=8 for uio_in -> te16_core.pin_in, and W=1 for the chip's
// rst_n, which arrives from outside with no relation to our clock.
`default_nettype none
module pin_sync #(parameter W = 8) (
    input  wire         clk,
    input  wire [W-1:0] pin_raw,
    output reg  [W-1:0] pin_clean
);
  reg [W-1:0] meta;
  always @(posedge clk) begin
    meta      <= pin_raw;
    pin_clean <= meta;
  end
endmodule
`default_nettype wire
