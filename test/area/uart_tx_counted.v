/* SPDX-License-Identifier: Apache-2.0 */
`default_nettype none

// 8N1 UART, LSB first. All inputs are synchronous to clk.
// A rising clock edge accepts data iff send && !busy && rst_n.
// Requests while busy are ignored, not queued. Holding send high repeats frames
// with one idle clock between them. Reset aborts a frame on the next clock edge.
// CLKS_PER_BIT is a build-time constant >= 1, not a run-time divider register.
module uart_tx_counted #(
    parameter integer CLKS_PER_BIT = 434
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       send,
    input  wire [7:0] data,
    output wire       tx,
    output wire       busy
);
    localparam integer TIMER_WIDTH = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;
    localparam integer RELOAD_VALUE = CLKS_PER_BIT - 1;
    localparam [TIMER_WIDTH-1:0] RELOAD = RELOAD_VALUE[TIMER_WIDTH-1:0];

    reg [TIMER_WIDTH-1:0] ticks_left;
    reg [3:0] bits_left;
    reg [8:0] shift;

    // The output is a flip-flop output, without a combinational bit selector.
    assign tx = shift[0];
    assign busy = (bits_left != 0);

    always @(posedge clk) begin
        if (!rst_n) begin
            ticks_left <= 0;
            bits_left <= 0;
            shift <= 9'h1ff;
        end else if (!busy) begin
            if (send) begin
                // The start bit occupies the output immediately. Shifting in
                // ones supplies the stop bit and restores the idle level.
                shift <= {data, 1'b0};
                bits_left <= 4'd10;
                ticks_left <= RELOAD;
            end
        end else if (ticks_left == 0) begin
            ticks_left <= RELOAD;
            shift <= {1'b1, shift[8:1]};
            bits_left <= bits_left - 1'b1;
        end else begin
            ticks_left <= ticks_left - 1'b1;
        end
    end

    // synthesis translate_off
    initial begin
        if (CLKS_PER_BIT < 1) $fatal(1, "CLKS_PER_BIT must be at least 1");
    end
    // synthesis translate_on
endmodule
