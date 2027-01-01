# Offline candidate only. Never open a device, load an image or change PF0.
if {[version -short] ne "2026.2"} {error "Use Vivado 2026.2"}
set repo [file normalize $::env(V80_AMR)]
if {[exec git -C $repo rev-parse HEAD] ne "fb12f13808b70adaf002a3f2a25c85434cbd3643" ||
    [exec git -C $repo status --porcelain --ignored --untracked-files=all] ne ""} {
    error "Expected a pristine pinned amr_vivado_designs checkout"
}
set ref $repo/alveo_v80/platforms/v80_base
set proj_name v80_base
create_project -force $proj_name ./project -part xcv80-lsva4737-2MHP-e-S
set_property board_part xilinx.com:v80:part0:2.0 [current_project]
set_property ip_repo_paths $ref/ip [current_project]
update_ip_catalog
set_property segmented_configuration true [current_project]
add_files -fileset constrs_1 [list $ref/xdc/impl.xdc $ref/xdc/impl.pins.xdc]
set_property used_in_synthesis false [get_files *impl*.xdc]
source $ref/scripts/config_bd.tcl
source ../../../scripts/v80/app_sources.tcl
foreach dir $includes {
    set headers [glob -nocomplain -directory $dir *.svh */*.svh]
    if {[string match */2dprf_sv/src/includes $dir]} {
        lappend headers {*}[glob -directory $dir *.sv]
    }
    if {[llength $headers]} {
        add_files -norecurse $headers
        set_property file_type {Verilog Header} [get_files $headers]
    }
}
add_files -norecurse ../../../src/v80/pf1.v
update_compile_order -fileset sources_1

current_bd_instance /PF1
set sc [get_bd_cells smartconnect_pf1]
set_property -dict {CONFIG.NUM_MI 2 CONFIG.NUM_CLKS 2} $sc
set wiz [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wizard clocks]
# PolyMem uses both 2x edges between core edges. Model the shifted
# waveform explicitly so STA pairs the same edges as the RTL simulation.
set_property -dict {
    CONFIG.PRIM_SOURCE Global_buffer CONFIG.PRIM_IN_FREQ 100.000
    CONFIG.PHASESHIFT_MODE WAVEFORM
    CONFIG.CLKOUT_USED true,true,false,false,false,false,false
    CONFIG.CLKOUT_REQUESTED_OUT_FREQUENCY 50.000,100.000,100.000,100.000,100.000,100.000,100.000
    CONFIG.CLKOUT_REQUESTED_PHASE 0.000,180.000,0.000,0.000,0.000,0.000,0.000
    CONFIG.USE_LOCKED true
} $wiz
set reset [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset app_reset]
create_bd_cell -type module -reference pf1_matrix matrix
connect_bd_net [get_bd_pins s_axi_aclk] [get_bd_pins clocks/clk_in1]
connect_bd_net [get_bd_pins s_axi_aresetn] [get_bd_pins app_reset/ext_reset_in]
connect_bd_net [get_bd_pins clocks/locked] [get_bd_pins app_reset/dcm_locked]
connect_bd_net [get_bd_pins clocks/clk_out1] [get_bd_pins matrix/s_axi_aclk] \
    [get_bd_pins app_reset/slowest_sync_clk] [get_bd_pins smartconnect_pf1/aclk1]
connect_bd_net [get_bd_pins clocks/clk_out2] [get_bd_pins matrix/mem_clk]
connect_bd_net [get_bd_pins app_reset/peripheral_aresetn] [get_bd_pins matrix/s_axi_aresetn]
connect_bd_intf_net [get_bd_intf_pins smartconnect_pf1/M01_AXI] [get_bd_intf_pins matrix/S_AXI]
current_bd_instance /
set seg [get_bd_addr_segs PF1/matrix/S_AXI/*]
if {[llength $seg] != 1} {error "Missing matrix segment"}
assign_bd_address -offset 0x020200800000 -range 0x00800000 \
    -target_address_space [get_bd_addr_spaces cips/CPM_PCIE_NOC_1] $seg
foreach n {0 1 2 3} {
    exclude_bd_addr_seg -target_address_space [get_bd_addr_spaces cips/FPD_CCI_NOC_$n] $seg
}
validate_bd_design
if {[get_property CONFIG.PHASESHIFT_MODE $wiz] ne "WAVEFORM"} {error "Unexpected clock shift mode"}
if {[get_property CONFIG.C_EXT_RESET_HIGH $reset] != 0} {error "Expected active-low reset"}
save_bd_design
set bd [get_files ${proj_name}.bd]
add_files -norecurse [make_wrapper -files $bd -top]
set_property top ${proj_name}_wrapper [current_fileset]
update_compile_order -fileset sources_1
puts "PASS: validated offline V80 PF1 design"
