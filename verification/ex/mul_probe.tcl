read_verilog -sv [file join [file dirname [info script]] mul_probe.sv]
synth_design -top mul_probe -part xc7a35tfgg484-2 -mode out_of_context
report_utilization -file utilization.rpt
set dsps [llength [get_cells -hier -filter {REF_NAME == DSP48E1}]]
puts "DSP48E1 count = $dsps"
if {$dsps == 0} {error "multiplier failed DSP inference"}
