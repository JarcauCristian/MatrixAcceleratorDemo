# Run in runs/v80/synth. The platform supplies both related clocks.
set part xcv80-lsva4737-2MHP-e-S
if {[version -short] ne "2026.2"} {error "Use Vivado 2026.2"}
create_project -in_memory -part $part
set_param general.maxThreads 8
source ../../../scripts/v80/app_sources.tcl
read_xdc ../../../scripts/v80/app.xdc
synth_design -top v80_app -mode out_of_context -flatten_hierarchy rebuilt -part $part
report_utilization -file utilization.rpt
report_utilization -hierarchical -file hierarchy.rpt
report_clocks -file clocks.rpt
report_timing_summary -report_unconstrained -file timing.rpt
report_ram_utilization -file ram.rpt
if {[llength [get_cells -quiet -hier -filter {IS_BLACKBOX == 1}]]} {error "Unresolved cells"}
foreach clock {core memory} {
    if {![llength [get_clocks -quiet $clock]]} {error "Missing $clock clock"}
}
foreach block {i_cva6_core i_matrix_accelerator i_ram} {
    if {![llength [get_cells -quiet -hier $block]]} {error "Missing $block hierarchy"}
}
set urams [llength [get_cells -quiet -hier -filter {REF_NAME =~ URAM* && IS_PRIMITIVE}]]
if {$urams < 256} {error "Too few UltraRAMs for 9 MiB: $urams"}
write_checkpoint -force app.dcp
puts "PASS: synthesized v80_app for $part"
