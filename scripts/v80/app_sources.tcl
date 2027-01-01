# Resolve both device-specific memory implementations from the locked inputs.
set sources {}
set includes {}
set defs {PRF_DOUBLE_FREQ COMMON_CELLS_ASSERTS_OFF TARGET_SYNTHESIS TARGET_VIVADO USE_ULTRA_RAM V80_APP}
set fd [open ../soc.f]
foreach line [split [read $fd] "\n"] {
    if {[string match +incdir+* $line]} { lappend includes [string range $line 8 end] }
    if {![string match /* $line] || [string match //* $line]} continue
    if {[regexp {/common_verification-|/src/tests/|/deprecated/|/(instr_tracer|instr_tracer_pkg|dmi_test|axi_sim_mem)\.sv$} $line]} continue
    if {[file tail $line] eq "true_dual_one_clock.sv"} {
        set peer [lsearch -inline $sources */memory_templates/simple_dual_one_clock.sv]
        if {$peer eq ""} {error "Missing PolyMem template directory"}
        set line [file join [file dirname $peer] true_dual_one_clock.sv]
    } elseif {[file tail $line] eq "tc_sram_wrapper.sv"} {
        set util [file dirname $line]
        lappend sources [file normalize $util/../../../vendor/pulp-platform/fpga-support/rtl/SyncSpRamBeNx64.sv]
        set line $util/tc_sram_fpga_wrapper.sv
    }
    lappend sources $line
}
close $fd
foreach name {ram_wrapper uart_mock v80_app} {
    lappend sources [file normalize ../../../src/v80/$name.sv]
}
set_property include_dirs $includes [current_fileset]
set_property verilog_define $defs [current_fileset]
read_verilog -sv $sources
