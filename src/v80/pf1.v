// Vivado module reference. SmartConnect decodes the aligned 8 MiB aperture.
module pf1_matrix(
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi, ASSOCIATED_RESET s_axi_aresetn, FREQ_HZ 50000000" *)
    input wire s_axi_aclk,
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input wire s_axi_aresetn,
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 mem_clk CLK" *)
    (* X_INTERFACE_PARAMETER = "FREQ_HZ 100000000" *)
    input wire mem_clk,
    input wire [22:0] s_axi_awaddr, s_axi_araddr,
    input wire [2:0] s_axi_awprot, s_axi_arprot,
    input wire [31:0] s_axi_wdata,
    input wire [3:0] s_axi_wstrb,
    input wire s_axi_awvalid, s_axi_wvalid, s_axi_bready, s_axi_arvalid, s_axi_rready,
    output wire s_axi_awready, s_axi_wready, s_axi_bvalid, s_axi_arready, s_axi_rvalid,
    output wire [1:0] s_axi_bresp, s_axi_rresp,
    output wire [31:0] s_axi_rdata
);
    v80_app app(
        .clk(s_axi_aclk), .rst_n(s_axi_aresetn), .clk_2x(mem_clk),
        .awaddr({9'b0,s_axi_awaddr}), .araddr({9'b0,s_axi_araddr}),
        .wdata(s_axi_wdata), .wstrb(s_axi_wstrb),
        .awvalid(s_axi_awvalid), .wvalid(s_axi_wvalid), .bready(s_axi_bready),
        .arvalid(s_axi_arvalid), .rready(s_axi_rready),
        .awready(s_axi_awready), .wready(s_axi_wready), .bvalid(s_axi_bvalid),
        .arready(s_axi_arready), .rvalid(s_axi_rvalid),
        .bresp(s_axi_bresp), .rresp(s_axi_rresp), .rdata(s_axi_rdata)
    );
endmodule
