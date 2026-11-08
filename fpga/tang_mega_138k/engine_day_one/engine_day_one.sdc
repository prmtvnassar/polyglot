# Intended routed timing target; synthesis-only day-one gate does not consume
# this file or establish timing closure. No board pin mapping is selected here.
create_clock -name clk -period 20.000 [get_ports {clk}]
