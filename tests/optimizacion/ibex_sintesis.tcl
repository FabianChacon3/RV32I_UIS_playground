if {$argc != 4} { error "Expected source file, native register file, writeback parameter and output directory" }
lassign $argv source regfile wb output
set source [file normalize $source]
set regfile [file normalize $regfile]
set output [file normalize $output]
file mkdir $output
cd $output
read_verilog $source
read_verilog -sv $regfile
set xdc [open constraints.xdc w]
puts $xdc {create_clock -name core_clk -period 15.000 [get_ports clk]}
puts $xdc {set_input_delay -clock core_clk -max 2.000 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
puts $xdc {set_input_delay -clock core_clk -min 0.000 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
puts $xdc {set_output_delay -clock core_clk -max 2.000 [get_ports -filter {DIRECTION == OUT}]}
puts $xdc {set_output_delay -clock core_clk -min 0.000 [get_ports -filter {DIRECTION == OUT}]}
close $xdc
read_xdc constraints.xdc
synth_design -top ibex_fpga -part xc7a35tcpg236-1 -mode out_of_context -generic WB=$wb -flatten_hierarchy rebuilt
report_utilization -file utilization_synth.rpt
report_utilization -hierarchical -file hierarchy_synth.rpt
report_timing_summary -file timing_synth.rpt
