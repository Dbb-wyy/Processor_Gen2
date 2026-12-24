set root [file normalize [file join [file dirname [info script]] ../..]]
set f [open $root/tools/filelists/fabric.f r]
while {[gets $f src] >= 0} {read_verilog -sv $root/$src}
close $f
read_verilog -sv $root/verification/bus/timing_shell.sv
synth_design -top timing_shell -part xc7a35tfgg484-2 -mode out_of_context -generic ROM_FILE=rom.mem -generic RAM_FILE=ram.mem
create_clock -name sys -period 10 [get_ports clk]
opt_design
place_design
report_timing -max_paths 3 -file placed_paths.rpt
route_design
report_timing_summary -file fabric_timing.rpt
report_utilization -file fabric_util.rpt
report_timing -max_paths 5 -file fabric_paths.rpt
foreach t {max min} {
    set path [get_timing_paths -delay_type $t -max_paths 1]
    puts "fabric $t slack [get_property SLACK $path]"
    if {[get_property SLACK $path]<0} {error "fabric timing check failed"}
}
