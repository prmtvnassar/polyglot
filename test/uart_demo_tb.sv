`timescale 1ns/1ps
`default_nettype none
module uart_demo_tb;
    reg clk_50m = 0;
    always #10 clk_50m = !clk_50m;
    reg reset_button_n = 1;
    wire uart_tx;
    uart_demo dut (.*);

    task receive_u;
        integer bit_index;
        reg [7:0] value;
        begin
            @(negedge uart_tx);
            #4340; // Half an 8680 ns bit, from the actual start transition.
            if (uart_tx !== 0) $fatal(1, "start");
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                #8680; value[bit_index] = uart_tx;
            end
            #8680;
            if (uart_tx !== 1 || value !== 8'h55) $fatal(1, "board data/stop");
        end
    endtask
    initial begin
        repeat (4) receive_u(); // Includes FPGA power-up initialization.
        #123; reset_button_n = 0; // Deliberately asynchronous button phase.
        #50;
        if (uart_tx !== 1) $fatal(1, "board reset");
        #117; reset_button_n = 1;
        repeat (4) receive_u();
        $display("PASS: board power-up, eight U bytes, asynchronous reset/restart");
        $finish;
    end
    initial begin #2000000; $fatal(1, "board watchdog"); end
endmodule
