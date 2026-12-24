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
read_verilog -sv $root/rtl/platform/davinci_loader.sv
read_xdc $root/rtl/platform/davinci_lite.xdc
read_xdc $root/rtl/platform/loader_rx.xdc
synth_design -top davinci_loader -part xc7a35tfgg484-2 -include_dirs $root/rtl/core
if {[llength [get_pins -hier -filter {REF_PIN_NAME == D && NAME =~ *rx_sync_reg?0?/D}]] != 1} {
    error "review UART RX synchronizer constraint"
}
opt_design
place_design
route_design
report_timing_summary -file timing.rpt
report_utilization -file utilization.rpt
report_drc -file drc.rpt
# Keep the default rule deck and severity. The frozen 3-cycle multiply
# leaves some DSP pipeline registers unused. Review all other reports.
set f [open drc.rpt r]
set report [read $f]
close $f
set reviewed [regexp -all -line {^DPOP-[12]#[0-9]+ Warning$} $report]
if {$reviewed != [llength [get_drc_violations -quiet]]} {
    error "unreviewed board DRC, inspect drc.rpt"
}
puts "DSP pipeline advisories: $reviewed"
report_io -file pins.rpt
report_cdc -details -file cdc.rpt
if {[get_msg_config -count -severity {CRITICAL WARNING}] > 0} {error "review critical warnings"}
if {[llength [get_cells -hier -filter {REF_NAME == BSCANE2}]] != 0} {error "unexpected USER chain"}

foreach t {max min} {
    set path [get_timing_paths -delay_type $t -max_paths 1]
    if {![llength $path] || [get_property SLACK $path]<0} {error "M09 timing failed"}
}
write_bitstream -force loader.bit
