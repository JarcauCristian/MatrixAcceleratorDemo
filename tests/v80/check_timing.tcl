# Run in runs/v80/synth. Change only the in-memory timing constraints.
open_checkpoint app.dcp
source ../../../scripts/v80/verify_application.tcl
proc must_fail {reason} {
    if {![catch {verify_application} err] || ![string match "*$reason*" $err]} {
        error "Expected $reason, got: $err"
    }
    puts "Rejected: $err"
}
verify_application
create_clock -name memory -period 10 -waveform {5.667 10.667} [get_ports clk_2x]
must_fail "clock phase"
verify_application 5.667
create_clock -name memory -period 10 -waveform {5 10} [get_ports clk_2x]
set bad_coverage {1. checking no_clock (0)
4. checking unconstrained_internal_endpoints (1)
 There are 0 pins that are not constrained for maximum delay.
 There are 1 pins that are not constrained for maximum delay due to constant clock.
v80_base_i/PF1/matrix/inst/app/soc/i_ram/mem_reg_uram_0/DIN_A[0]}
if {![catch {verify_coverage $bad_coverage} err] || ![string match "*review timing coverage*" $err]} {
    error "Expected rejection of an unconstrained application pin, got: $err"
}
puts "Rejected: $err"
create_clock -name memory -period 10 -waveform {0 5} [get_ports clk_2x]
must_fail "clock phase"
create_clock -name memory -period 12 -waveform {5 11} [get_ports clk_2x]
must_fail "memory period"
create_clock -name memory -period 10 -waveform {5 10} [get_ports clk_2x]
set_false_path -from [get_clocks core] -to [get_clocks memory]
must_fail "missing timed paths"
puts "PASS: application timing coverage controls"
