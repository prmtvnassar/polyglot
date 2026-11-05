/* SPDX-License-Identifier: Apache-2.0 */
`default_nettype none

// 8N1 UART, LSB first. All inputs are synchronous to clk.
// A rising clock edge accepts data iff send && !busy && rst_n.
// Requests while busy are ignored, not queued. Holding send high repeats frames
// with one idle clock between them. Reset aborts a frame on the next clock edge.
// CLKS_PER_BIT is a build-time constant >= 1, not a run-time divider register.
module uart_tx #(
    parameter integer CLKS_PER_BIT = 434
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       send,
    input  wire [7:0] data,
    output reg        tx,
    output reg        busy
);
    localparam integer TIMER_WIDTH = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;
    localparam integer RELOAD_VALUE = CLKS_PER_BIT - 1;
    localparam [TIMER_WIDTH-1:0] RELOAD = RELOAD_VALUE[TIMER_WIDTH-1:0];

    reg [TIMER_WIDTH-1:0] ticks_left;
    reg [8:0] shift;

    // Reload while idle as well as at bit boundaries. This needs only a
    // reload/decrement selector, not a third "hold old timer" data path.
    always @(posedge clk) begin
        if (!rst_n || !busy || ticks_left == 0) ticks_left <= RELOAD;
        else ticks_left <= ticks_left - 1'b1;
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            busy <= 1'b0;
            tx <= 1'b1;
            shift <= 0;
        end else if (!busy) begin
            if (send) begin
                // A '1' marker follows the eight data bits. It becomes the
                // stop bit and prevents an all-zero byte from ending early.
                shift <= {1'b1, data};
                tx <= 1'b0;
                busy <= 1'b1;
            end
        end else if (ticks_left == 0) begin
            if (shift == 0) begin
                // Marker was emitted ONE WHOLE BIT ago; stop is now complete.
                busy <= 1'b0;
            end else begin
                tx <= shift[0];
                shift <= {1'b0, shift[8:1]};
            end
        end
    end

    // synthesis translate_off
    initial begin
        if (CLKS_PER_BIT < 1) $fatal(1, "CLKS_PER_BIT must be at least 1");
    end
    // synthesis translate_on
endmodule
