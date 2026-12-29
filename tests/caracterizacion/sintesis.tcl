# Compare the existing RTL with the same FPGA and synthesis settings.
# Usage: vivado -mode batch -source sintesis.tcl -tclargs TOP BITS isolated|integrated OUT
if {$argc != 4 && $argc != 6 && $argc != 7 && $argc != 8 && $argc != 11} { error "Expected TOP BITS isolated|integrated OUT ?SYNC SYNTH_ONLY BLOCK_MONO?" }
lassign $argv top bits mode output sync synth_only block_mono early_branch branch_fast fast_imem fast_dmem
if {$argc == 4} { set sync 0; set synth_only 0 }
if {$argc < 7} { set block_mono 0 }
if {$argc < 8} { set early_branch 0 }
if {$argc < 11} { set branch_fast 0; set fast_imem 0; set fast_dmem 0 }
set output [file normalize $output]
set repo [file normalize [file join [file dirname [info script]] ../..]]
set part xc7a35tcpg236-1
file mkdir $output
cd $output

foreach source [lsort [glob -directory [file join $repo core monociclo] *.v]] {
    if {$mode eq "isolated" && [file tail $source] in {Instruction_memory.v Data_memory.v My_memory.v}} { continue }
    read_verilog $source
}
if {$mode eq "isolated"} {
    read_verilog [file join $repo tests pipeline memoria_irq memorias_sintesis.v]
} elseif {$mode eq "integrated"} {
    foreach memory [glob -directory [file join $repo tests pipeline memoria] *.mem] {
        file copy -force $memory $output
    }
} else { error "Unknown mode $mode" }
foreach source [lsort [glob -directory [file join $repo core pipeline] *.v]] { read_verilog $source }

set xdc [open constraints.xdc w]
puts $xdc {create_clock -name core_clk -period 15.000 [get_ports clk]}
puts $xdc {set_input_delay -clock core_clk -max 2.000 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
puts $xdc {set_input_delay -clock core_clk -min 0.000 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
puts $xdc {set_output_delay -clock core_clk -max 2.000 [get_ports -filter {DIRECTION == OUT}]}
puts $xdc {set_output_delay -clock core_clk -min 0.000 [get_ports -filter {DIRECTION == OUT}]}
close $xdc
read_xdc constraints.xdc
set sync_parameter [expr {$top eq "RV32I" ? "SYNC_IMEM" : "SYNC_MEM"}]
set generics [list MEM_ADDR_BITS=$bits $sync_parameter=$sync]
if {$top eq "RV32I"} { lappend generics SYNC_DMEM=$block_mono }
if {$top eq "RV32I_Pipe_IRQ"} { lappend generics EARLY_BRANCH=$early_branch BRANCH_FAST=$branch_fast FAST_IMEM=$fast_imem FAST_DMEM=$fast_dmem }
set args [list -top $top -part $part -generic $generics -flatten_hierarchy rebuilt]
if {$mode eq "isolated"} { lappend args -mode out_of_context }
synth_design {*}$args
report_utilization -file utilization_synth.rpt
report_utilization -hierarchical -file hierarchy_synth.rpt
report_timing_summary -file timing_synth.rpt
if {$mode eq "isolated" || $synth_only} { exit }

opt_design
place_design
phys_opt_design
route_design
report_route_status -file route.rpt
report_utilization -file utilization_route.rpt
report_utilization -hierarchical -file hierarchy_route.rpt
report_timing_summary -check_timing_verbose -file timing_route.rpt
report_timing -max_paths 10 -file critical_route.rpt
report_timing -from [all_registers] -to [all_registers] -max_paths 10 -file reg_to_reg.rpt
report_drc -file drc.rpt

set metrics [open timing.csv w]
puts $metrics "top,bits,period_ns,category,slack_ns,requirement_ns,datapath_ns,start,end"
foreach category {all registers} {
    set options {}
    if {$category eq "registers"} { set options [list -from [all_registers] -to [all_registers]] }
    set path [get_timing_paths -delay_type max -max_paths 1 {*}$options]
    if {[llength $path] != 1} { error "No timing path for $category" }
    puts $metrics "$top,$bits,15,$category,[get_property SLACK $path],[get_property REQUIREMENT $path],[get_property DATAPATH_DELAY $path],[get_property STARTPOINT_PIN $path],[get_property ENDPOINT_PIN $path]"
}
close $metrics
