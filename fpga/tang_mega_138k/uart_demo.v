/* SPDX-License-Identifier: Apache-2.0 */
`default_nettype none

// Board-only wrapper. Sends ASCII U continuously through the onboard debugger.
// FPGA initial state is intentional here; no initial state is used in ASIC RTL.
module uart_demo (
    input  wire clk_50m,
    input  wire reset_button_n,
    output wire uart_tx
);
    (* ASYNC_REG = "TRUE", syn_preserve = 1 *) reg [1:0] reset_pipe = 2'b00;
    always @(posedge clk_50m or negedge reset_button_n) begin
        if (!reset_button_n) reset_pipe <= 2'b00;
        else reset_pipe <= {reset_pipe[0], 1'b1};
    end

    wire [7:0] outputs;
    wire [7:0] unused_uio_out;
    wire [7:0] unused_uio_oe;
    tt_um_prmtvnassar_protocol_emulator chip (
        .clk(clk_50m), .rst_n(reset_pipe[1]), .ena(1'b1),
        .ui_in(8'h55), .uio_in(8'h01), .uo_out(outputs),
        .uio_out(unused_uio_out), .uio_oe(unused_uio_oe)
    );
    assign uart_tx = outputs[0];
    wire _unused = &{outputs[7:1], unused_uio_out, unused_uio_oe, 1'b0};
endmodule
