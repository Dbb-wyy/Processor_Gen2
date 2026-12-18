set root [file normalize [file join [file dirname [info script]] ../..]]
read_verilog -sv [list $root/rtl/debug/scan_dtm.sv $root/verification/dtm/probe.sv]
synth_design -top dtm_probe -part xc7a35tfgg484-2 -flatten_hierarchy none
# Da Vinci Lite guide pp. 37, 153. Bank 0 design checks only.
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property PACKAGE_PIN V4 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -period 20 -name sys [get_ports clk]
create_clock -period 100 -name scan [get_pins cs/TCK]
if {[llength [get_cells -hier -filter {REF_NAME == BSCANE2}]] != 2} {error "missing USER chains"}
# Both mailboxes are stable until the return handshake. Bound all crossing
# paths to less than one period of the faster domain, including toggle routing.
foreach {src dst} {scan sys sys scan} {
    set_max_delay -datapath_only 15 -from [get_clocks $src] -to [get_clocks $dst]
}
opt_design
place_design
route_design
report_timing_summary -file timing.rpt
report_cdc -details -file cdc.rpt
set fh [open cdc.rpt r]
set report [read $fh]
close $fh
if {[regexp {CDC-[0-9]+ +Critical} $report]} {error "unresolved critical CDC paths"}
report_utilization -file utilization.rpt
report_drc -file drc.rpt
foreach type {max min} {
    set path [get_timing_paths -delay_type $type -max_paths 1]
    if {![llength $path] || [get_property SLACK $path]<0} {error "timing failed"}
}
write_bitstream -force dtm.bit
