module splitter_tb;
    logic clk = 0, rst_n = 0, en = 0;
    always #10 clk = ~clk;
    ma_pkg::dtype_t dtype;
    logic [255:0] data;
    logic [31:0] lanes [7:0];
    logic advance;
    vectorial_splitter #(.IN_DATA_WIDTH(256)) dut(
        .clk, .rst_n, .reset(1'b0), .en, .dtype, .op_in(data), .op_out(lanes), .next(advance)
    );

    task automatic check(input ma_pkg::dtype_t kind, input int bits, input bit sign_extend);
        int sample;
        dtype = kind;
        en = 1;
        for (int batch = 0; batch < 32/bits; batch++) begin
            @(negedge clk);
            for (int lane = 0; lane < 8; lane++) begin
                sample = 32'(data >> ((8*batch+lane)*bits));
                if (bits == 8) sample = sign_extend ? int'(signed'(sample[7:0])) : int'(sample[7:0]);
                if (bits == 16) sample = sign_extend ? int'(signed'(sample[15:0])) : int'(sample[15:0]);
                if (lanes[lane] !== sample)
                    $fatal(1,"dtype=%0d batch=%0d lane=%0d got %h expected %h",
                           kind,batch,lane,lanes[lane],sample);
            end
        end
    endtask

    initial begin
        for (int i = 0; i < 32; i++) data[8*i+:8] = 8'(37*i+17);
        repeat (3) @(negedge clk);
        rst_n = 1;
        check(ma_pkg::INT8,8,1);
        check(ma_pkg::UINT8,8,0);
        check(ma_pkg::INT16,16,1);
        check(ma_pkg::UINT16,16,0);
        check(ma_pkg::INT32,32,1);
        check(ma_pkg::UINT32,32,0);
        $display("PASS: vector splitter 112 lane checks");
        $finish;
    end
endmodule
