// SPDX-License-Identifier: Apache-2.0
// Integration-only synthesis boundary. The imported PIO RTL is unchanged.
// A single 50 MHz source clocks APB and execution; this is not a host bridge.
`default_nettype none
module pio_day_one_top (
    input  wire        clk,
    input  wire        resetn_ext,
    input  wire [31:0] gpio_in,
    output wire [31:0] gpio_out,
    output wire [31:0] gpio_dir,
    output wire        irq0,
    output wire        irq1,
    input  wire [11:0] PADDR,
    input  wire        PENABLE,
    input  wire        PWRITE,
    input  wire [3:0]  PSTRB,
    input  wire [31:0] PWDATA,
    input  wire        PSEL,
    output wire [31:0] PRDATA,
    output wire        PREADY,
    output wire        PSLVERR
);
    // Assert asynchronously; deassert only after two clock edges. The PIO
    // retains its upstream internal reset/synchronizer behavior as well.
    (* async_reg = "true" *) reg [1:0] reset_release;
    always @(posedge clk or negedge resetn_ext) begin
        if (!resetn_ext)
            reset_release <= 2'b00;
        else
            reset_release <= {reset_release[0], 1'b1};
    end

    pio_ahb #(.AW(12)) core (
        .clk(clk), .pclk(clk), .resetn(reset_release[1]),
        .cmatpg(1'b0), .cmbist(1'b0),
        .gpio_in(gpio_in), .gpio_out(gpio_out), .gpio_dir(gpio_dir),
        .irq0(irq0), .irq1(irq1),
        .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE),
        .PSTRB(PSTRB), .PPROT(3'b000), .PWDATA(PWDATA), .PSEL(PSEL),
        .APBACTIVE(1'b1), .PRDATA(PRDATA), .PREADY(PREADY),
        .PSLVERR(PSLVERR)
    );
endmodule
`default_nettype wire
