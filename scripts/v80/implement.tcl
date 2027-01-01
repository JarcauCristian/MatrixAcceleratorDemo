# Implement the reference platform offline. No image generation or device access.
open_project project/v80_base.xpr
generate_target all [get_files v80_base.bd]
set_property strategy Performance_Auto_3 [get_runs impl_1]
launch_runs impl_1 -to_step route_design -jobs 4
wait_on_run impl_1
set status [get_property STATUS [get_runs impl_1]]
if {![string match "route_design Complete*" $status]} {error "Implementation: $status"}
close_project
source ../../../scripts/v80/finish_route.tcl
