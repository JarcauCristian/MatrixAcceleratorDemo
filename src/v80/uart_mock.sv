// No serial port in the V80 application. Terminate UART accesses with SLVERR.
module uart_mock(input logic clk, rst_n, AXI_LITE.Slave axi, output wire tx, input wire rx);
    logic addr, data;
    assign tx = 1;
    assign axi.aw_ready = !addr;
    assign axi.w_ready = !data;
    assign axi.b_valid = addr && data;
    assign axi.b_resp = 2'b10;
    assign axi.r_data = '0;
    assign axi.r_resp = 2'b10;
    assign axi.ar_ready = !axi.r_valid;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            addr <= 0;
            data <= 0;
            axi.r_valid <= 0;
        end else begin
            if (axi.aw_valid && axi.aw_ready) addr <= 1;
            if (axi.w_valid && axi.w_ready) data <= 1;
            if (axi.b_valid && axi.b_ready) begin
                addr <= 0;
                data <= 0;
            end
            if (axi.ar_ready) axi.r_valid <= axi.ar_valid;
            else if (axi.r_ready) axi.r_valid <= 0;
        end
    end
endmodule
