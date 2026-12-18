# Run via Vivado batch. Default is inspection only.
set target [lindex $argv 0]
if {$target ni {{} inspect program dtm}} {error "unsupported bitstream"}
set image [expr {$target eq "dtm" ? "m043/dtm.bit" : "m041/probe.bit"}]
set bit [file normalize [file join [file dirname [info script]] ../../build $image]]
if {$target eq "dtm"} {
    set root [file normalize [file join [file dirname [info script]] ../..]]
    set dir [file dirname $bit]
    exec python3 $root/tools/check_jtag.py
    foreach src {rtl/debug/scan_dtm.sv verification/dtm/probe.sv tools/dtm/build.tcl} {
        if {[file mtime $root/$src] > [file mtime $bit]} {error "rebuild stale DTM bitstream"}
    }
    foreach {file pattern} {cdc.rpt {CDC-[0-9]+ +Critical} sim/result.log {Fatal:}} {
        set f [open $dir/$file r]
        set txt [read $f]
        close $f
        if {[regexp $pattern $txt]} {error "review $file before programming"}
        if {$file eq "sim/result.log" && ![string match {*PASS: USER2/3*} $txt]} {error "simulation not passed"}
    }
}
open_hw_manager
connect_hw_server -url localhost:3121
set targets [get_hw_targets -quiet */xilinx_tcf/Digilent/*]
if {[llength $targets] != 1} {error "Expected exactly one Digilent target: [get_hw_targets]"}
current_hw_target [lindex $targets 0]
set_property PARAM.FREQUENCY 1000000 [current_hw_target]
open_hw_target
set devs [get_hw_devices]
puts "JTAG devices: $devs TCK=[get_property PARAM.FREQUENCY [current_hw_target]]"
if {[llength $devs] != 1 || ![string match xc7a35t_* [lindex $devs 0]]} {error "unexpected chain"}
set dev [lindex $devs 0]
if {$target in {program dtm}} {
    set_property PROGRAM.FILE $bit $dev
    program_hw_devices $dev
}
refresh_hw_device -update_hw_probes false $dev
set done [get_property REGISTER.IR.BIT5_DONE $dev]
puts "JTAG DONE=$done"
close_hw_target
disconnect_hw_server
close_hw_manager
if {$target in {program dtm} && $done ne "1"} {error "FPGA configuration DONE check failed"}
