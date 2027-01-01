# Implement the reference platform offline. No image generation or device access.
open_project project/v80_base.xpr
generate_target all [get_files v80_base.bd]
set_property strategy Performance_Auto_3 [get_runs impl_1]
launch_runs impl_1 -to_step route_design -jobs 4
wait_on_run impl_1
set status [get_property STATUS [get_runs impl_1]]
if {![string match "route_design Complete*" $status]} {error "Implementation: $status"}
open_run impl_1
report_route_status -file route_status.rpt
report_timing_summary -report_unconstrained -file routed_timing.rpt
report_utilization -file routed_utilization.rpt
report_drc -file routed_drc.rpt
report_clock_interaction -file clock_interaction.rpt
report_bus_skew -file routed_bus_skew.rpt
report_cdc -details -file routed_cdc.rpt
report_clocks -file routed_clocks.rpt
report_io -file routed_io.rpt
check_timing -verbose -file routed_coverage.rpt
if {[llength [get_cells -quiet -hier -filter {IS_BLACKBOX == 1}]]} {error "Unresolved cells"}
source ../../../scripts/v80/verify_route.tcl
verify_route
source ../../../scripts/v80/verify_application.tcl
verify_application
foreach analysis {min max} {
    set path [get_timing_paths -delay_type $analysis -max_paths 1]
    if {![llength $path] || ![string is double -strict [get_property SLACK $path]] ||
        [get_property SLACK $path] < 0} {error "Check $analysis timing"}
}
puts "PASS: routed offline candidate with nonnegative setup and hold slack"
