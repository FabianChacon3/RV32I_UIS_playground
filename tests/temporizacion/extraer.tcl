# Reproduce the base implementation and inspect distinct endpoint groups.
if {$argc != 1} { error "Expected output directory" }
set target [file normalize [lindex $argv 0]]
set script [file normalize [file join [file dirname [info script]] ../caracterizacion/sintesis.tcl]]
set argv [list RV32I_Pipe_IRQ 16 integrated $target 1 0 0 0]
set argc [llength $argv]
source $script

# Keep the exact routed checkpoint locally for follow-up analysis.
write_checkpoint -force [file join $target routed.dcp]
report_methodology -file methodology.rpt
set source_regs [all_registers]
set groups {
    imem_address {NAME =~ imem/* && REF_NAME =~ RAMB*}
    imem_logic {NAME =~ imem/* && REF_NAME =~ FD*}
    dmem_bram {NAME =~ dmem/* && REF_NAME =~ RAMB*}
    dmem_logic {NAME =~ dmem/* && REF_NAME =~ FD*}
    pc {NAME =~ pcF_reg* && REF_NAME =~ FD*}
    decode {NAME =~ *D_reg* && REF_NAME =~ FD*}
    execute {NAME =~ *E_reg* && REF_NAME =~ FD*}
    memory {NAME =~ *M_reg* && REF_NAME =~ FD*}
    writeback {NAME =~ *W_reg* && REF_NAME =~ FD*}
    csr {NAME =~ csrs/* && REF_NAME =~ FD*}
    regfile {NAME =~ regs/* && REF_NAME =~ RAM*}
}
set csv [open endpoint_groups.csv w]
puts $csv "group,rank,slack_ns,requirement_ns,datapath_ns,start,end"
foreach {name filter} $groups {
    set cells [get_cells -quiet -hierarchical -filter $filter]
    if {[llength $cells] == 0} {
        puts "No cells for group $name"
        continue
    }
    set pins [get_pins -quiet -of_objects $cells -filter {DIRECTION == IN}]
    set paths [get_timing_paths -quiet -from $source_regs -to $pins -delay_type max -max_paths 5 -nworst 1]
    if {[llength $paths] == 0} {
        puts "No timing paths for group $name"
        continue
    }
    report_timing -from $source_regs -to $pins -delay_type max -max_paths 5 -nworst 1 -file paths_$name.rpt
    set rank 0
    foreach path $paths {
        incr rank
        puts $csv "$name,$rank,[get_property SLACK $path],[get_property REQUIREMENT $path],[get_property DATAPATH_DELAY $path],[get_property STARTPOINT_PIN $path],[get_property ENDPOINT_PIN $path]"
    }
}
close $csv
report_timing -delay_type min -max_paths 10 -file hold.rpt
report_high_fanout_nets -max_nets 30 -file fanout.rpt
