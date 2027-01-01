// Isolate byte strobes on a short DMA request from matrix shape handling.
module dma_tb;
    logic clk = 0, rst_n = 0;
    always #10 clk = ~clk;
    AXI_BUS #(.AXI_ADDR_WIDTH(64), .AXI_DATA_WIDTH(256),
              .AXI_ID_WIDTH(4), .AXI_USER_WIDTH(4)) axi();
    logic request, ready, done, valid, data_ready;
    logic [255:0] data;
    localparam logic [63:0] BASE = 64'h4_0000_0fe0;
    dma #(.ADDR_WIDTH(64), .DATA_WIDTH(256)) dut(
        .clk, .rst_n, .aclk(clk), .arst_n(rst_n), .axi,
        .write_valid_i(request), .write_ready_o(ready), .write_done_o(done),
        .write_addr_i(BASE), .write_len_i(64'd52), .write_data_i(data),
        .write_data_valid_i(valid), .write_data_ready_o(data_ready), .write_data_mask_i('1),
        .read_valid_i('0), .read_addr_i('0), .read_len_i('0), .read_data_ready_i('0),
        .read_ready_o(), .read_done_o(), .read_data_o(), .read_data_valid_o()
    );

    initial begin
        repeat (200) @(posedge clk);
        $fatal(1,"partial DMA timeout");
    end

    initial begin
        request = 0;
        valid = 0;
        axi.ar_ready = 0;
        axi.r_valid = 0;
        axi.aw_ready = 0;
        axi.w_ready = 0;
        axi.b_valid = 0;
        axi.b_resp = 0;
        axi.b_id = 0;
        axi.b_user = 0;
        repeat (4) @(negedge clk);
        rst_n = 1;
        request = 1;
        while (!ready) @(negedge clk);
        @(negedge clk);
        request = 0;
        for (int i = 0; i < 2; i++) begin
            valid = 1;
            data = i == 0 ? {32{8'h12}} : {32{8'h34}};
            do @(posedge clk); while (!data_ready);
            @(negedge clk);
        end
        valid = 0;
        for (int i = 0; i < 2; i++) begin
            while (!axi.w_valid) @(negedge clk);
            if (!axi.w_last || axi.w_strb !== (i == 0 ? 32'hffff_ffff : 32'h000f_ffff) ||
                axi.w_data[159:0] !== (i == 0 ? {20{8'h12}} : {20{8'h34}}) ||
                (i == 0 && axi.w_data[255:160] !== {12{8'h12}}))
                $fatal(1,"partial DMA beat %0d last=%b strb=%h",i,axi.w_last,axi.w_strb);
            axi.w_ready = 1;
            @(negedge clk);
            axi.w_ready = 0;
            if (!axi.aw_valid || axi.aw_addr !== BASE + (i == 0 ? 0 : 32) || axi.aw_len != 0)
                $fatal(1,"incorrect one-beat burst at %h",axi.aw_addr);
            axi.aw_ready = 1;
            @(negedge clk);
            axi.aw_ready = 0;
            repeat (5) @(negedge clk);
            if (done || !axi.b_ready) $fatal(1,"invalid completion before B");
            axi.b_valid = 1;
            @(negedge clk);
            axi.b_valid = 0;
        end
        while (!done) @(negedge clk);
        $display("PASS: DMA 52 bytes across 4 KiB, strobes 32 + 20");
        $finish;
    end
endmodule
