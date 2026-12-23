source $root/rtl/platform/davinci_soc.xdc
set sys [get_clocks -of_objects [get_pins mmcm/CLKOUT0]]
if {[llength $sys]!=1 || [get_property PERIOD $sys]!=10.0} {error "expected 100MHz"}
set chains [get_cells -quiet -hier -filter {REF_NAME == BSCANE2}]
if {[llength $chains]!=2*$debug} {error "unexpected USER chains"}
if {$debug} {
    create_clock -name scan -period 100 [get_pins user_scan.cs/TCK]
    foreach {src dst} [list scan $sys $sys scan] {
        set_max_delay -datapath_only 9 -from [get_clocks $src] -to [get_clocks $dst]
    }
}
# Asynchronous inputs. Only exempt the first D pin of each synchronizer.
foreach {ports pattern count} {
    uart_rxd *rx_sync_reg?0?/D 1
    iic_scl *scl_sync_reg?0?/D 1
    iic_sda *sda_sync_reg?0?/D 1
} {
    set first [get_pins -hier -filter "NAME =~ $pattern"]
    if {[llength $first]!=$count} {error "check $ports first stage: $first"}
    set_false_path -from [get_ports $ports] -to $first
}
set_false_path -from [get_ports {key[*] sd_cd}] -to [get_pins {soc/gpio/meta_reg[0]/D soc/gpio/meta_reg[1]/D soc/gpio/meta_reg[2]/D}]
set_false_path -to [get_pins -hier -filter {REF_PIN_NAME == PRE && NAME =~ *reset_pipe*}]
# Internal pad budgets. SD and flash use at least four system cycles per half bit.
set inputs [get_ports {sd_miso flash_dq[*]}]
set_input_delay -clock $sys -max 1.0 $inputs
set_input_delay -clock $sys -min 0 $inputs
set outputs [get_ports {uart_txd led[*] sd_cs sd_clk sd_mosi iic_scl iic_sda flash_cs_n flash_dq[0] pwm_pin[*]}]
set_output_delay -clock $sys -max 1.0 $outputs
set_output_delay -clock $sys -min 0 $outputs
opt_design
place_design
phys_opt_design
route_design
if {[get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]<0} {phys_opt_design -directive Explore}
write_checkpoint -force routed.dcp
report_clocks -file clocks.rpt
report_timing_summary -report_unconstrained -check_timing_verbose -file timing.rpt
report_timing -max_paths 300 -slack_lesser_than 0 -path_type summary -file failed.rpt
report_utilization -file utilization.rpt
report_cdc -details -file cdc.rpt
source $root/tools/board/synchronizers.tcl
report_drc -file drc.rpt
report_io -file io.rpt
report_route_status -file route.rpt
foreach t {max min} {
    set path [get_timing_paths -delay_type $t -max_paths 1]
    puts "Board $t slack [get_property SLACK $path]"
    if {[get_property SLACK $path]<0} {error "board timing failed"}
}
if {[get_msg_config -count -severity {CRITICAL WARNING}] > 0} {error "review critical warnings"}
puts "PASS board timing DEBUG_EN=$debug"
