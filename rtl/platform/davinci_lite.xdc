set_property -dict {PACKAGE_PIN V4 IOSTANDARD LVCMOS33} [get_ports sys_clk]
create_clock -name sys -period 20 [get_ports sys_clk]
set_property -dict {PACKAGE_PIN U7 IOSTANDARD LVCMOS33 PULLTYPE PULLUP} [get_ports sys_rst_n]
set_property -dict {PACKAGE_PIN W21 IOSTANDARD LVCMOS33 DRIVE 8 SLEW SLOW} [get_ports uart_txd]
# External push button only drives async preset of the reset synchronizer.
set_false_path -from [get_ports sys_rst_n] -to [get_pins -hier -filter {REF_PIN_NAME == PRE && NAME =~ *reset_pipe*}]
# Asynchronous TX. Give the registered output an explicit 12 ns pad budget.
set_output_delay -clock sys -max 8 [get_ports uart_txd]
set_output_delay -clock sys -min 0 [get_ports uart_txd]
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
