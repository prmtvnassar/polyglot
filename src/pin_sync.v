// Pin cleaning (docs/isa.md section 6): two flip-flops in a row on each outside input, so a
// change at a clock edge settles before the engine sees it. Costs 2 clocks of delay; no reset.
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
