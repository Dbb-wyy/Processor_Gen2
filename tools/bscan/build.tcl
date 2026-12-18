set root [file normalize [file join [file dirname [info script]] ../..]]
read_verilog -sv $root/verification/bscan/probe.sv
synth_design -top bscan_probe -part xc7a35tfgg484-2
# Da Vinci Lite guide pp. 37, 153. Bank 0 design checks only.
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set bs [get_cells -hier -filter {REF_NAME == BSCANE2}]
if {[llength $bs] != 1} {error "missing BSCANE2"}
create_clock -name scan_tck -period 100.0 [get_pins $bs/TCK]
opt_design
place_design
route_design
report_timing_summary -file timing.rpt
report_utilization -file utilization.rpt
report_drc -file drc.rpt
if {[get_property SLACK [get_timing_paths -delay_type max -max_paths 1]] < 0 ||
    [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]] < 0} {error "timing failed"}
write_bitstream -force probe.bit
