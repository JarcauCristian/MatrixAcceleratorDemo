# Run after report_drc on the open implementation.
proc verify_route {} {
    if {![report_route_status -boolean_check ROUTED_FULLY] ||
        [report_route_status -boolean_check ERRORS_IN_ROUTES]} {
        error "incomplete routing: inspect route_status.rpt"
    }
    set violations [get_drc_violations -filter {SEVERITY == Error || SEVERITY == "Critical Warning"}]
    if {[llength $violations]} {
        error "routed DRC failed: [lindex $violations 0]; inspect routed_drc.rpt"
    }
}
