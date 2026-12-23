set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
foreach {n pin} {
    sys_clk V4 sys_rst_n U7 key[0] W9 key[1] Y9 led[0] AB21 led[1] AB22
    uart_rxd T20 uart_txd W21 sd_miso T21 sd_mosi V22 sd_clk U22 sd_cs R19 sd_cd P20
    iic_scl W22 iic_sda AA20 flash_cs_n T19 flash_dq[0] P22 flash_dq[1] R22
    flash_dq[2] P21 flash_dq[3] R21 pwm_pin[0] V5 pwm_pin[1] AB1 pwm_pin[2] AA4 pwm_pin[3] AA1
} {
    set_property PACKAGE_PIN $pin [get_ports $n]
    set_property IOSTANDARD LVCMOS33 [get_ports $n]
}
set_property PULLTYPE PULLUP [get_ports {sys_rst_n key[*] sd_cd sd_miso uart_rxd iic_scl iic_sda flash_dq[*] flash_cs_n sd_cs}]
set_property SLEW FAST [get_ports {sd_cs sd_clk sd_mosi flash_cs_n flash_dq[0] iic_sda iic_scl}]
create_clock -name ref50 -period 20 [get_ports sys_clk]
