create_clock -name clk_50m -period 20.000 [get_ports {clk_50m}]
// Only the external asynchronous reset assertion is excluded. Deassertion
// passes through the two-stage reset synchronizer before reaching the UART.
set_false_path -from [get_ports {reset_button_n}]
// UART is asynchronous to the PC. This is a nominal board-output budget;
// inspect internal timing and measure baud separately from this constraint.
set_output_delay -clock clk_50m -max 2.000 [get_ports {uart_tx}]
set_output_delay -clock clk_50m -min 0.000 [get_ports {uart_tx}]
