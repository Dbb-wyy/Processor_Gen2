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
set debug [lindex $argv 0]
sources $root tools/filelists/io_soc.f
read_verilog -sv $root/rtl/debug/scan_dtm.sv
read_verilog -sv $root/rtl/platform/davinci_soc.sv
synth_design -top davinci_soc -part xc7a35tfgg484-2 -include_dirs $root/rtl/core -generic DEBUG_EN=$debug
write_checkpoint -force synth.dcp
if {[lindex $argv 1] ne "synth"} {source $root/tools/board/route.tcl}
