`include "soc_parameters.svh"

// AXI4-Lite application boundary, synchronous to clk. Addresses are byte
// offsets relative to the application, independent of shell BAR placement.
module v80_app (
    input logic clk, clk_2x, rst_n,
    input logic [31:0] awaddr, wdata, araddr,
    input logic [3:0] wstrb,
    input logic awvalid, wvalid, bready, arvalid, rready,
    output logic awready, wready, bvalid, arready, rvalid,
    output logic [1:0] bresp, rresp,
    output logic [31:0] rdata
);
    localparam logic [31:0] BASE = 32'h10000;
    logic running, done, seen_status, write_busy;
    logic [7:0] saved_status, status, stop_byte;
    logic status_write, have_addr, have_data, pending_read;
    logic [31:0] addr, data, host_rdata;
    logic [3:0] strb;

    // Collect AW and W independently. A read may proceed while only one
    // half of a write has arrived. Serialize accesses to the physical port.
    assign awready = rst_n && !have_addr && !bvalid;
    assign wready = rst_n && !have_data && !bvalid;
    wire write = have_addr && have_data;
    assign arready = rst_n && !rvalid && !pending_read && !write;
    wire read = arvalid && arready;
    wire [31:0] access_addr = write ? addr : araddr;
    wire [31:0] offset = access_addr - BASE;
    wire busy = write ? write_busy : running;
    wire memory = !busy && offset < 32'(`SOC_RAM_LENGTH) && offset[1:0] == 0;
    wire host_en = (write || read) && memory;

    matrix_accelerator_soc soc (
        .clk, .clk_2x, .rst_n(running), .rx(1'b1), .tx(),
        .host_en, .host_we(write), .host_addr(offset[22:0]), .host_wdata(data),
        .host_strb(strb), .host_rdata, .status, .stop_byte, .status_write
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            running <= 0;
            write_busy <= 0;
            done <= 0;
            seen_status <= 0;
            saved_status <= 0;
            addr <= 0;
            data <= 0;
            strb <= 0;
            have_addr <= 0;
            have_data <= 0;
            pending_read <= 0;
            bvalid <= 0;
            rvalid <= 0;
            bresp <= 0;
            rresp <= 0;
            rdata <= 0;
        end else begin
            // Write decode runs one cycle after the last AW/W handshake.
            // A simultaneous stop must not grant the host retroactive access.
            write_busy <= running;
            if (running && status_write) seen_status <= 1;
            if (running && stop_byte == 8'hff) begin
                saved_status <= seen_status ? status : 8'hff;
                running <= 0;
                done <= 1;
            end
            if (awvalid && awready) begin
                have_addr <= 1;
                addr <= awaddr;
            end
            if (wvalid && wready) begin
                have_data <= 1;
                data <= wdata;
                strb <= wstrb;
            end
            if (bready) bvalid <= 0;
            if (write) begin
                have_addr <= 0;
                have_data <= 0;
                bvalid <= 1;
                bresp <= memory ? 0 : 2;
                if (addr == 0 && strb == 15 && (data == 0 || (data == 1 && !write_busy))) begin
                    running <= data[0];
                    done <= 0;
                    seen_status <= 0;
                    saved_status <= 0;
                    bresp <= 0;
                end
            end
            if (rready) rvalid <= 0;
            if (pending_read) begin
                rdata <= host_rdata;
                rvalid <= 1;
                pending_read <= 0;
            end
            if (read) begin
                rvalid <= !memory;
                pending_read <= memory;
                rresp <= 0;
                case (araddr)
                    4: rdata <= {16'b0,saved_status,6'b0,done,running};
                    8: rdata <= 32'h56383001;
                    default: begin
                        rdata <= 0;
                        if (!memory) rresp <= 2;
                    end
                endcase
            end
        end
    end
endmodule
