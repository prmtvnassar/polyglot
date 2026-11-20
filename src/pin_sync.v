// Pin cleaning (docs/isa.md section 6): two flip-flops in a row on each input pin.
// A pin can change right at a clock edge and leave the first flop undecided for a moment.
// The second flop gives it a full clock to settle, so every part of the engine sees one level.
// Cost: a pin change reaches the engine 2 clocks later (40 ns at 50 MHz).
// No reset: whatever the flops power up with is flushed 2 clocks after the pins are steady,
// long before the engine can run (loading alone takes 64 clocks).
`default_nettype none
module pin_sync (
    input  wire       clk,
    input  wire [7:0] pin_raw,     // straight from uio_in
    output reg  [7:0] pin_clean    // to te16_core.pin_in
);
  reg [7:0] meta;
  always @(posedge clk) begin
    meta      <= pin_raw;
    pin_clean <= meta;
  end
endmodule
