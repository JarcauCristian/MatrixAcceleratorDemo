`include "soc_parameters.svh"

// Single owner per cycle: host while held in reset, AXI during execution.
module ram_wrapper (
    input logic clk, rst_n,
    AXI_BUS.Slave axi,
    input logic host_en, host_we,
    input logic [22:0] host_addr,
    input logic [31:0] host_wdata,
    input logic [3:0] host_strb,
    output logic [31:0] host_rdata
);
    logic req, we, valid;
    logic [63:0] addr;
    logic [255:0] wd, rd;
    logic [31:0] strb;
    axi_to_mem_intf #(
        .ADDR_WIDTH(64), .DATA_WIDTH(256), .ID_WIDTH(axi.AXI_ID_WIDTH),
        .USER_WIDTH(axi.AXI_USER_WIDTH), .NUM_BANKS(1)
    ) bridge (
        .clk_i(clk), .rst_ni(rst_n), .slv(axi),
        .mem_req_o(req), .mem_gnt_i(req), .mem_addr_o(addr),
        .mem_wdata_o(wd), .mem_strb_o(strb), .mem_we_o(we),
        .mem_rvalid_i(valid), .mem_rdata_i(rd), .busy_o(), .mem_atop_o()
    );
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) valid <= 0;
        else valid <= req;

    localparam int ROWS = int'(`SOC_RAM_LENGTH / 32);
    (* ram_style = "ultra" *) logic [255:0] mem [0:ROWS-1];
    wire [17:0] row = rst_n ? addr[22:5] : host_addr[22:5];
    wire [255:0] data = rst_n ? wd : {8{host_wdata}};
    wire [31:0] mask = rst_n ? strb : {28'b0,host_strb} << {host_addr[4:2],2'b0};
    logic [2:0] lane;
    always_ff @(posedge clk) begin
        if (rst_n ? req : host_en) begin
            lane <= host_addr[4:2];
            if (rst_n ? we : host_we) begin
                for (int i=0; i<32; i++)
                    if (mask[i]) mem[row][8*i+:8] <= data[8*i+:8];
            end else rd <= mem[row];
        end
    end
    assign host_rdata = rd[32*lane+:32];
endmodule
