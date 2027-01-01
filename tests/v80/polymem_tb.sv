// Same edge relationship as soc_tb: fast rising edges bisect core half cycles.
module polymem_tb;
    logic clk = 0, clk_2x = 0, rst_n = 0;
    always #10 clk = ~clk;
    always #5 clk_2x = ~clk_2x;
    ma_data_bus bus(clk, rst_n);
    ma_memory dut(.clk_2x, .intf(bus));

    // Include both coordinates so that aliasing or permuting banks changes data.
    function automatic logic [31:0] value(input int row, col);
        return 32'h8000_0000 | (row << 10) | col;
    endfunction

    task automatic write_row(input int row, col, input logic [7:0] mask);
        @(posedge clk);
        #1;
        bus.rez = '{10'(row), 10'(col), prf_dtypes::ROW, 1'b1, mask};
        for (int k = 0; k < 8; k++)
            bus.rez_data[k*32+:32] = value(row,col+k) ^ (mask == '1 ? 0 : '1);
    endtask

    task automatic check_tile(input int row, col, input logic [7:0] mask);
        for (int i = 0; i < 8; i++) begin
            @(posedge clk);
            #1;
            bus.rez = '0;
            bus.op1 = '{10'(row+i), 10'(col), prf_dtypes::ROW, 1'b1, '1};
            bus.op2 = '{10'(row), 10'(col+i), prf_dtypes::COL, 1'b1, '1};
            // Read on the second fast edge; capture on the following fast edge.
            @(posedge clk);
            #6;
            for (int k = 0; k < 8; k++) begin
                if (bus.op1_data[k*32+:32] !== (value(row+i,col+k) ^ {32{mask[k]}}))
                    $fatal(1,"row (%0d,%0d): got %h",row+i,col+k,bus.op1_data[k*32+:32]);
                if (bus.op2_data[k*32+:32] !== (value(row+k,col+i) ^ {32{mask[i]}}))
                    $fatal(1,"column (%0d,%0d): got %h",row+k,col+i,bus.op2_data[k*32+:32]);
            end
            bus.op1 = '0;
            bus.op2 = '0;
        end
    endtask

    initial begin
        bus.op1 = '0;
        bus.op2 = '0;
        bus.rez = '0;
        bus.rez_data = '0;
        repeat (4) @(negedge clk);
        if (bus.op1_data !== '0 || bus.op2_data !== '0)
            $fatal(1,"PolyMem outputs not cleared on reset");
        rst_n = 1;
        for (int i = 0; i < 8; i++) begin
            write_row(i,0,'1);
            write_row(i+1016,1016,'1);
            write_row(i+17,35,'1);
            // Each pair with the origin differs in exactly one upper bit.
            for (int b = 3; b < 10; b++) begin
                write_row(i+(1<<b),0,'1);
                write_row(i,1<<b,'1);
            end
        end
        check_tile(0,0,0);
        for (int b = 3; b < 10; b++) begin
            check_tile(1<<b,0,0);
            check_tile(0,1<<b,0);
        end
        check_tile(1016,1016,0);
        check_tile(17,35,0);
        for (int i = 0; i < 8; i++) write_row(i+17,35,8'h93);
        check_tile(17,35,8'h93);
        $display("PASS: PolyMem 144 paired row/column reads, 2304 lane checks");
        $finish;
    end
endmodule
