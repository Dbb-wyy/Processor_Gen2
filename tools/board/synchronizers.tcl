# report_cdc can omit asynchronous input ports. Check the routed FF pairs too.
set out [open synchronizers.rpt w]
foreach {port first second} {
    uart_rxd soc/receiver/rx_sync_reg[0] soc/receiver/rx_sync_reg[1]
    iic_scl soc/i2c/scl_sync_reg[0] soc/i2c/scl_sync_reg[1]
    iic_sda soc/i2c/sda_sync_reg[0] soc/i2c/sda_sync_reg[1]
    key[0] soc/gpio/meta_reg[0] soc/gpio/sync_reg[0]
    key[1] soc/gpio/meta_reg[1] soc/gpio/sync_reg[1]
    sd_cd soc/gpio/meta_reg[2] soc/gpio/sync_reg[2]
} {
    foreach name [list $first $second] {
        set cell [get_cells $name]
        if {[llength $cell]!=1 || ![get_property ASYNC_REG $cell]} {error "check ASYNC_REG on $name"}
    }
    set loads [get_pins -leaf -of_objects [get_nets -segments -of_objects [get_pins $first/Q]] -filter {DIRECTION == IN}]
    if {[llength $loads]!=1 || [get_property NAME $loads] ne "$second/D"} {error "check $first loads: $loads"}
    set sources [all_fanin -flat -startpoints_only -to [get_pins $first/D]]
    if {[llength $sources]!=1 || [get_property NAME $sources] ne $port} {error "check $port sources: $sources"}
    puts $out "PASS $port $first $second"
}
close $out
