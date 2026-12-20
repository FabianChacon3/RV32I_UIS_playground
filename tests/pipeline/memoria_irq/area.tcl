set bench [file dirname [file normalize [info script]]]
set repo [file normalize [file join $bench ../../..]]
if {$argc != 2} {
    error "Usage: vivado -mode batch -source area.tcl -tclargs PIPELINE_RTL OUTPUT_DIR"
}
set rtl [file normalize [lindex $argv 0]]
set output [file normalize [lindex $argv 1]]
file mkdir $output

foreach module {regfile ImmExt Main_decoder ALU_decoder alu_top zero_extend_comp shifter_top mux2_1 mux8_1_32 and32 or32 xor32} {
    read_verilog [file join $repo core monociclo $module.v]
}
read_verilog [file join $bench memorias_sintesis.v]
read_verilog [lsort [glob -directory $rtl *.v]]

synth_design -top RV32I_Pipe_IRQ -part xc7a35tcpg236-1 -mode out_of_context -flatten_hierarchy rebuilt
report_utilization -file [file join $output utilizacion.rpt]
report_utilization -hierarchical -file [file join $output jerarquia.rpt]

set evidence [open [file join $output registros_trap.csv] w]
puts $evidence "celda,primitiva"
foreach cell [lsort [get_cells -hierarchical -filter {REF_NAME =~ FD*}]] {
    if {[regexp {(^|/)(trapM|trapW|interruptM|interruptW|trapCauseM|trapCauseW|trapCodeM|trapCodeW)_reg} $cell]} {
        puts $evidence "$cell,[get_property REF_NAME $cell]"
    }
}
close $evidence
