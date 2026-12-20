set_property -dict {PACKAGE_PIN T20 IOSTANDARD LVCMOS33 PULLTYPE PULLUP} [get_ports uart_rxd]
# Asynchronous serial input, only the first stage is exempt.
set_false_path -from [get_ports uart_rxd] -to [get_pins -hier -filter {REF_PIN_NAME == D && NAME =~ *rx_sync_reg?0?/D}]
