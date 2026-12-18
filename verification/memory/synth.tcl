set root [file normalize [file join [file dirname [info script]] ../..]]
read_verilog -sv [list $root/rtl/core/core_types_pkg.sv $root/rtl/generated/soc_map_pkg.sv $root/rtl/memory/local_memory.sv]
synth_design -part xc7a35tfgg484-2 -top local_memory -mode out_of_context -generic ROM_FILE=rom.mem -generic RAM_FILE=ram.mem
report_utilization -file utilization.rpt
set count [llength [get_cells -hier -filter {REF_NAME == RAMB36E1}]]
set half [llength [get_cells -hier -filter {REF_NAME == RAMB18E1}]]
puts "RAMB36=$count RAMB18=$half"
if {$count*2+$half != 74} {error "expected 37 BRAM36 equivalents"}
