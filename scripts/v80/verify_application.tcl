# Identify the application clocks by their physical sinks, independent of
# clock-wizard names. Refuse to certify a routed shell without the payload.
proc application_clock {block pattern minimum period} {
    set cells [get_cells -quiet -hier -filter "IS_PRIMITIVE && REF_NAME =~ URAM* && NAME =~ $pattern"]
    if {[llength $cells] < $minimum} {error "missing $block UltraRAMs"}
    set pins [get_pins -of_objects $cells -filter IS_CLOCK]
    set clock [get_clocks -quiet -of_objects $pins]
    if {[llength $clock] != 1} {error "expected one $block clock"}
    if {abs([get_property PERIOD $clock] - $period) > 0.001} {error "unexpected $block period"}
    return $clock
}

proc verify_coverage {checks} {
    if {[string first "checking no_clock (0)" $checks] < 0} {
        error "review timing coverage: no_clock"
    }
    if {[string first "checking unconstrained_internal_endpoints (0)" $checks] >= 0} {return}
    # This AMR revision has seven constant-clock CPM controls per channel
    # on two GT quads. Require the exact set; never exempt an application pin.
    set expected {}
    foreach quad {2 3} {
        foreach channel {0 1 2 3} {
            foreach control {PHYESMADAPTSAVE RXDLYALIGNREQ RXMLDCHAINDONE RXMLDCHAINREQ RXPHALIGNREQ RXPHSETINITREQ RXPHSHIFT180} {
                lappend expected "v80_base_i/cips/inst/cpm_0/inst/gt_quad_inst$quad/inst/quad_inst/CH${channel}_$control"
            }
        }
    }
    set lines [split $checks "\n"]
    if {[string first "checking unconstrained_internal_endpoints (56)" $checks] < 0 ||
        [string first "56 pins that are not constrained for maximum delay due to constant clock." $checks] < 0} {
        error "review timing coverage: unconstrained internal endpoints"
    }
    foreach pin $expected {
        if {[lsearch -exact $lines $pin] < 0} {error "review timing coverage: unexpected endpoint list"}
    }
    puts "Review: 56 constant-clock CPM GT controls in the reference platform"
}

proc verify_application {{memory_edge 5.000}} {
    if {![llength [get_cells -quiet -hier -filter {IS_PRIMITIVE && NAME =~ *i_cva6_core/* && REF_NAME =~ FD*}]]} {
        error "missing CPU"
    }
    set core [application_clock core *soc/i_ram/* 160 20.0]
    set memory [application_clock memory *i_matrix_accelerator/i_memory/* 128 10.0]
    set c [lindex [get_property WAVEFORM $core] 0]
    set m [lindex [get_property WAVEFORM $memory] 0]
    if {abs(fmod($m - $c + 30.0, 10.0) - $memory_edge) > 0.001} {error "unexpected clock phase"}
    foreach src [list $core $memory] dst [list $memory $core] {
        foreach analysis {min max} {
            # Vivado can return an object for a false path with no slack.
            set path [get_timing_paths -quiet -from $src -to $dst -delay_type $analysis -max_paths 1]
            if {![llength $path] || [get_property EXCEPTION $path] eq "False Path" ||
                ![string is double -strict [get_property SLACK $path]]} {
                error "missing timed paths $src to $dst ($analysis)"
            }
        }
    }
    verify_coverage [check_timing -verbose -return_string]
    puts "Verified CPU, application memories and timed clock crossings"
}
