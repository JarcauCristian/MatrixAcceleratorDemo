# Run in runs/v80/platform. Preserve the original placement and routes.
if {[version -short] ne "2026.2"} {error "Use Vivado 2026.2"}
open_checkpoint project/v80_base.runs/impl_1/v80_base_wrapper_routed.dcp
source ../../../scripts/v80/verify_application.tcl
source ../../../scripts/v80/verify_route.tcl
verify_application
report_timing_summary -file before_shift.rpt

# Move the MMCM output by two 3 GHz VCO cycles. The return direction
# has more margin than the address paths into the PolyMem cascades.
set mmcm [get_cells -hier -filter {REF_NAME == MMCME5 && NAME =~ */PF1/clocks/*}]
if {[llength $mmcm] != 1 || [get_property CLKOUT1_PHASE $mmcm] != 180.0 ||
    [get_property PHASESHIFT_MODE $mmcm] ne "WAVEFORM"} {
    error "Unexpected PF1 clock generator"
}
set_property CLKOUT1_PHASE 204.000 $mmcm
report_route_status -file route_status.rpt
report_timing_summary -report_unconstrained -file routed_timing.rpt
report_utilization -file routed_utilization.rpt
report_clock_interaction -file clock_interaction.rpt
report_bus_skew -file routed_bus_skew.rpt
report_cdc -details -file routed_cdc.rpt
report_clocks -file routed_clocks.rpt
report_io -file routed_io.rpt
check_timing -verbose -file routed_coverage.rpt
report_drc -file routed_drc.rpt
if {[llength [get_cells -quiet -hier -filter {IS_BLACKBOX == 1}]]} {error "Unresolved cells"}
verify_route
verify_application 5.667
foreach analysis {min max} {
    set path [get_timing_paths -delay_type $analysis -max_paths 1]
    if {![llength $path] || ![string is double -strict [get_property SLACK $path]] ||
        [get_property SLACK $path] < 0} {error "Check $analysis timing"}
}
write_checkpoint -force candidate.dcp
puts "PASS: routed offline candidate with nonnegative setup and hold slack"
