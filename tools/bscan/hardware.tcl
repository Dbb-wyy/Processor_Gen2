# Run via Vivado batch. Default is inspection only.
set target [lindex $argv 0]
if {$target ni {{} inspect program dtm hello loader board0 board1}} {error "unsupported bitstream"}
set image [expr {$target eq "dtm" ? "m043/dtm.bit" : "m041/probe.bit"}]
if {$target eq "hello"} {set image m07/hello.bit}
if {$target eq "loader"} {set image m09/loader.bit}
if {$target in {board0 board1}} {set image m11/$target/davinci_soc.bit}
set bit [file normalize [file join [file dirname [info script]] ../../build $image]]
if {$target in {board0 board1}} {
    set root [file normalize [file join [file dirname [info script]] ../..]]
    exec python3 $root/tools/check_jtag.py
    exec python3 $root/tools/board/check_reports.py [file dirname $bit] [string index $target end]
    if {![file exists $bit]} {error "missing board bitstream"}
}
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
if {$target in {hello loader}} {
    set root [file normalize [file join [file dirname [info script]] ../..]]
    set dir [file dirname $bit]
    exec python3 $root/tools/check_jtag.py
    set deps [concat [glob $root/rtl/*/*.sv] [list $root/rtl/platform/davinci_lite.xdc $root/tools/filelists/soc.f $root/tools/filelists/core.f $root/tools/filelists/fabric.f $root/rtl/core/core_ports.svh]]
    if {$target eq "loader"} {
        lappend deps $root/rtl/platform/loader_rx.xdc $root/tools/boot/build.tcl $dir/loader.mem $root/software/boot/uart.c
        set f [open $dir/sim.log r]
        set result [read $f]
        close $f
        if {![string match {*PASS: G2U1*} $result]} {error "loader simulation not passed"}
    } else {
        lappend deps $root/tools/soc/build.tcl $dir/app.mem $dir/jump.mem
    }
    foreach src $deps {
        if {[file mtime $src] > [file mtime $bit]} {error "stale bitstream, rebuild $target"}
    }
    foreach {file pattern} {cdc.rpt {CDC-[0-9]+ +Critical} timing.rpt {VIOLATED}} {
        set f [open $dir/$file r]
        set txt [read $f]
        close $f
        if {[regexp $pattern $txt]} {error "review $file before programming"}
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
if {$target in {program dtm hello loader board0 board1}} {
    set_property PROGRAM.FILE $bit $dev
    program_hw_devices $dev
}
refresh_hw_device -update_hw_probes false $dev
set done [get_property REGISTER.IR.BIT5_DONE $dev]
puts "JTAG DONE=$done"
close_hw_target
disconnect_hw_server
close_hw_manager
if {$target in {program dtm hello loader board0 board1} && $done ne "1"} {error "FPGA configuration DONE check failed"}
