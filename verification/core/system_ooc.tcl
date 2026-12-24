set root [file normalize [file join [file dirname [info script]] ../..]]
set f [open $root/tools/filelists/fabric.f r]
while {[gets $f src] >= 0} {read_verilog -sv $root/$src}
close $f
foreach unit {rv32i_pkg fetch32 expand16 align16 execute32 muldiv machine core32} {read_verilog -sv $root/rtl/core/$unit.sv}
if {$argv in {io_soc debug_soc}} {
    set debug [expr {$argv eq "debug_soc"}]
    foreach unit {uart_tx uart_rx mtimer plic32} {read_verilog -sv $root/rtl/peripherals/$unit.sv}
    set f [open $root/tools/filelists/io.f r]
    while {[gets $f src] >= 0} {read_verilog -sv $root/$src}
    close $f
    read_verilog -sv $root/rtl/soc/io_soc.sv
    synth_design -top io_soc -include_dirs $root/rtl/core -part xc7a35tfgg484-2 -mode out_of_context -generic DEBUG_EN=$debug -generic CLK_HZ=100000000 -generic ROM_FILE=rom.mem -generic RAM_FILE=ram.mem
} elseif {$argv eq "irq_soc"} {
    foreach unit {uart_tx uart_rx mtimer plic32} {read_verilog -sv $root/rtl/peripherals/$unit.sv}
    read_verilog -sv $root/rtl/soc/mini_soc.sv
    read_verilog -sv $root/verification/soc/irq_shell.sv
    synth_design -top irq_shell -include_dirs $root/rtl/core -part xc7a35tfgg484-2 -mode out_of_context -generic ROM_FILE=rom.mem -generic RAM_FILE=ram.mem
} else {
    read_verilog -sv $root/verification/core/system_shell.sv
    set enable_m [expr {$argv in {rv32im rv32imc rv32imc_queue machine}}]
    set enable_c [expr {$argv in {rv32imc rv32imc_queue machine}}]
    set sys [expr {$argv eq "machine"}]
    set queue [expr {$argv eq "rv32imc_queue"}]
    synth_design -top system_shell -include_dirs $root/rtl/core -part xc7a35tfgg484-2 -mode out_of_context -generic SYS_EN=$sys -generic FETCH_QUEUE=$queue -generic C_EN=$enable_c -generic M_EN=$enable_m -generic ROM_FILE=rom.mem -generic RAM_FILE=ram.mem
}
create_clock -name sys -period 10 [get_ports clk]
opt_design
place_design
report_timing -max_paths 3 -file placed_paths.rpt
route_design
report_timing_summary -file system_timing.rpt
report_utilization -file system_util.rpt
report_timing -max_paths 5 -file system_paths.rpt
foreach t {max min} {
    set path [get_timing_paths -delay_type $t -max_paths 1]
    puts "fabric $t slack [get_property SLACK $path]"
    if {[get_property SLACK $path]<0} {error "fabric timing check failed"}
}
