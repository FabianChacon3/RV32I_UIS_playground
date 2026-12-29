if {$argc != 1} { error "Expected routed checkpoint directory" }
set target [file normalize [lindex $argv 0]]
cd $target
open_checkpoint [file join $target routed.dcp]
report_clock_interaction -file clock_interaction.rpt
report_qor_assessment -file qor_assessment.rpt
