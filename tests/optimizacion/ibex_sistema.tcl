if {$argc != 4} { error "Expected converted RTL, native register file, system RTL and output" }
lassign $argv source regfile system output
set source [file normalize $source]
set regfile [file normalize $regfile]
set system [file normalize $system]
set output [file normalize $output]
file mkdir $output
cd $output
read_verilog $source
read_verilog -sv $regfile
read_verilog $system
set xdc [open constraints.xdc w]
puts $xdc {create_clock -name core_clk -period 15.000 [get_ports clk]}
puts $xdc {set_input_delay -clock core_clk -max 2.000 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
puts $xdc {set_input_delay -clock core_clk -min 0.000 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
puts $xdc {set_output_delay -clock core_clk -max 2.000 [get_ports -filter {DIRECTION == OUT}]}
puts $xdc {set_output_delay -clock core_clk -min 0.000 [get_ports -filter {DIRECTION == OUT}]}
close $xdc
read_xdc constraints.xdc
synth_design -top ibex_system -part xc7a35tcpg236-1 -flatten_hierarchy rebuilt
report_utilization -file utilization_synth.rpt
report_utilization -hierarchical -file hierarchy_synth.rpt
report_timing_summary -file timing_synth.rpt
opt_design
place_design
phys_opt_design
route_design
report_utilization -file utilization_route.rpt
report_utilization -hierarchical -file hierarchy_route.rpt
report_route_status -file route.rpt
report_timing_summary -check_timing_verbose -file timing_route.rpt
report_timing -max_paths 10 -file critical_route.rpt
report_timing -from [all_registers] -to [all_registers] -max_paths 10 -file reg_to_reg.rpt
report_drc -file drc.rpt
