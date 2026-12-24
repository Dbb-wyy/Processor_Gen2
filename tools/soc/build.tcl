set root [file normalize [file join [file dirname [info script]] ../..]]
proc sources {root file} {
    set f [open $root/$file r]
    while {[gets $f line] >= 0} {
        if {[string match "-f *" $line]} {
            sources $root [lindex $line 1]
        } elseif {[string match "*.sv" $line]} {
            read_verilog -sv $root/$line
        }
    }
    close $f
}
sources $root tools/filelists/soc.f
read_xdc $root/rtl/platform/davinci_lite.xdc
synth_design -top davinci_lite -part xc7a35tfgg484-2 -include_dirs $root/rtl/core
create_clock -name scan -period 100 [get_pins observer_chain/TCK]
set_max_delay -datapath_only 15 -from [get_clocks sys] -to [get_clocks scan]
opt_design
place_design
route_design
report_timing_summary -file timing.rpt
report_utilization -file utilization.rpt
report_drc -file drc.rpt
if {[llength [get_drc_violations -quiet]]} {error "review board DRC before generating bitstream"}
report_io -file pins.rpt
report_cdc -details -file cdc.rpt
if {[get_msg_config -count -severity {CRITICAL WARNING}] > 0} {error "review critical warnings"}
if {[llength [get_cells -hier -filter {REF_NAME == BSCANE2}]] != 1} {error "check USER2"}

foreach t {max min} {
    set path [get_timing_paths -delay_type $t -max_paths 1]
    if {![llength $path] || [get_property SLACK $path]<0} {error "M07 timing failed"}
}
write_bitstream -force hello.bit
