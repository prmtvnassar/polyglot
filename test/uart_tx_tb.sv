`timescale 1ns/1ps
`default_nettype none
`ifndef UART_TX_MODULE
`define UART_TX_MODULE uart_tx
`endif
// Exhaustive byte/edge tests, independent of internal RTL signal names.
module uart_tx_tb;
    parameter integer DIVISOR = 434;
    reg clk = 0;
    always #10 clk = !clk;
    reg rst_n = 0;
    reg send = 0;
    reg [7:0] data = 0;
    wire tx, busy;
    `UART_TX_MODULE #(.CLKS_PER_BIT(DIVISOR)) dut (.*);

    task tick;
        begin @(posedge clk); #1; end
    endtask

    task reset;
        begin
            @(negedge clk); rst_n = 0; send = 0;
            tick();
            if (tx !== 1'b1 || busy !== 1'b0) $fatal(1, "reset/idle");
            @(negedge clk); rst_n = 1;
        end
    endtask

    task start(input [7:0] value);
        begin
            @(negedge clk); send = 1; data = value;
            tick();
            if (tx !== 1'b0 || busy !== 1'b1) $fatal(1, "accept/start");
        end
    endtask

    task frame(input [7:0] value, input keep_send);
        reg [9:0] expected;
        integer n;
        begin
            expected = {1'b1, value, 1'b0};
            for (n = 0; n < 10 * DIVISOR; n = n + 1) begin
                if (tx !== expected[n / DIVISOR] || busy !== 1'b1)
                    $fatal(1, "div=%0d byte=%02x clock=%0d tx=%b busy=%b",
                           DIVISOR, value, n, tx, busy);
                @(negedge clk);
                // Try to corrupt the input mid-frame, including at bit edges.
                if (!keep_send) begin
                    data = ~value;
                    send = (n < 9 * DIVISOR) && (n % 3 == 0);
                end
                tick();
            end
            if (tx !== 1'b1 || busy !== 1'b0) $fatal(1, "stop length/busy");
        end
    endtask

    integer byte_value, slot;
    initial begin
        reset();
        for (byte_value = 0; byte_value < 256; byte_value = byte_value + 1) begin
            start(byte_value[7:0]);
            frame(byte_value[7:0], 0);
            repeat (3) begin
                tick();
                if (tx !== 1'b1 || busy !== 1'b0) $fatal(1, "unwanted frame");
            end
        end
        start(8'h55);
        frame(8'h55, 1);
        tick(); // One idle clock, then acceptance of the held request.
        frame(8'h55, 1);
        reset();
        for (slot = 0; slot < 10; slot = slot + 1) begin
            start(8'h00);
            repeat (slot * DIVISOR) tick();
            reset();
            start(8'hA5);
            frame(8'hA5, 0);
        end
        $display("PASS: divisor=%0d, all 256 bytes, busy, repeat, reset in 10 slots", DIVISOR);
        $finish;
    end
    initial begin #100000000; $fatal(1, "watchdog"); end
endmodule
