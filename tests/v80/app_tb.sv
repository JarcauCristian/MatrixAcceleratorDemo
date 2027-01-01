// Host-side test: no hierarchical preloads, register pokes or RAM reads.
module app_tb;
`ifdef TARGET_VIVADO
    glbl glbl();
`endif
    logic clk = 0, clk_2x = 0, rst_n = 0;
    always #10 clk = ~clk;
    // Final PF1 MMCM: 204 degrees, 5.667 ns after each rising core edge.
    initial begin
        #0.667;
        forever #5 clk_2x = ~clk_2x;
    end
    logic [31:0] awaddr, wdata, araddr, rdata;
    logic [3:0] wstrb;
    logic [1:0] bresp, rresp;
    logic awvalid, awready, wvalid, wready, bvalid, bready;
    logic arvalid, arready, rvalid, rready;
    v80_app dut(.*);
    localparam int RAM = 'h10000;

    task automatic write(input int address, value, input logic [3:0] mask = '1,
                         input bit err = 0, input bit data_first = 0);
        awaddr = address;
        wdata = value;
        wstrb = mask;
        if (data_first) begin
            wvalid = 1;
            do @(posedge clk); while (!wready);
            @(negedge clk);
            wvalid = 0;
        end
        awvalid = 1;
        do @(posedge clk); while (!awready);
        @(negedge clk);
        awvalid = 0;
        if (!data_first) begin
            wvalid = 1;
            do @(posedge clk); while (!wready);
            @(negedge clk);
            wvalid = 0;
        end
        while (!bvalid) @(negedge clk);
        repeat (2) @(negedge clk);
        if (!bvalid || bresp !== (err ? 2 : 0)) $fatal(1,"write %h response %b",address,bresp);
        bready = 1;
        @(negedge clk);
        bready = 0;
    endtask

    task automatic read(input int address, output int value, input bit err = 0);
        araddr = address;
        arvalid = 1;
        do @(posedge clk); while (!arready);
        @(negedge clk);
        arvalid = 0;
        while (!rvalid) @(negedge clk);
        value = rdata;
        repeat (2) @(negedge clk);
        if (!rvalid || rdata !== value || rresp !== (err ? 2 : 0))
            $fatal(1,"read %h response %b",address,rresp);
        rready = 1;
        @(negedge clk);
        rready = 0;
    endtask

    // Observe the stop signal only to align the final bus handshake. All
    // data, status checks and commands still go through AXI-Lite.
    task automatic collide(input int address, input bit split);
        awaddr = address;
        wdata = 1;
        wstrb = 15;
        if (split) begin
            awvalid = 1;
            do @(posedge clk); while (!awready);
            @(negedge clk);
            awvalid = 0;
        end
        while (dut.stop_byte !== 8'hff) @(negedge clk);
        awvalid = !split;
        wvalid = 1;
        @(posedge clk);
        if (!wready || (!split && !awready)) $fatal(1,"missed completion edge");
        @(negedge clk);
        awvalid = 0;
        wvalid = 0;
        while (!bvalid) @(negedge clk);
        if (bresp !== 2) $fatal(1,"busy write accepted at completion: %h",address);
        bready = 1;
        @(negedge clk);
        bready = 0;
    endtask

    task automatic execute(input string name, input bit multiply, input bit restart = 0);
        int size, offset, value, expected;
        logic [31:0] image [0:4095];
        if (!$value$plusargs({name,"_words=%d"},size) ||
            !$value$plusargs({name,"_offset=%d"},offset) || size < 1 || size > 4096)
            $fatal(1,"missing image parameters");
        $readmemh({name,".hex"}, image, 0, size-1);
        write(0,0);
        read(4,value);
        if (value != 0) $fatal(1,"stale status");
        for (int i=0; i<size; i++) write(RAM+4*i,image[i],15,0,i[0]);
        for (int i=0; i<size; i++) begin
            read(RAM+4*i,value);
            if (value !== image[i]) $fatal(1,"upload mismatch word %0d",i);
        end
        write(0,1);
        read(4,value);
        if (value !== 1) $fatal(1,"missing busy");
        write(RAM,0,15,1);
        read(RAM,value,1);
        write(0,1,15,1);
        if (!multiply) collide(restart ? 0 : RAM+offset,restart);
        do read(4,value); while (value[0]);
        if (value !== 2) $fatal(1,"bad completion %h",value);
        for (int i=0; i<64; i++) begin
            read(RAM+offset+4*i,value);
            expected = 2*i-68;
            if (multiply) begin
                expected = 0;
                for (int k=0; k<8; k++) begin
                    int a, b;
                    a = 8*(i/8)+k;
                    b = 8*k+i%8;
                    expected += ((a*a+17*a+9)%113-57)*((3*b*b+7*b+11)%127-64);
                end
            end
            if (value !== expected)
                $fatal(1,"%s[%0d] = %0d expected %0d",name,i,value,expected);
        end
        $display("PASS: host %s 64/64", name);
    endtask

    initial begin
        repeat (200000) @(posedge clk);
        $fatal(1,"host timeout");
    end
    initial begin
        int value;
        awvalid=0; wvalid=0; arvalid=0; bready=0; rready=0;
        repeat (6) @(negedge clk);
        rst_n=1;
        if ($test$plusargs("bus")) begin
            int op, address, data;
            forever begin
                if ($fscanf(32'h80000000,"%d %h %h",op,address,data) != 3)
                    $fatal(1,"bad host command");
                value = 0;
                case (op)
                    0: read(address,value);
                    1: write(address,data);
                    2: ;
                    default: $fatal(1,"bad host operation");
                endcase
                $display("BUS %08x",value);
                $fflush();
                if (op == 2) break;
            end
        end else begin
            read(8,value);
            if (value !== 32'h56383001) $fatal(1,"wrong application ID");
            write(RAM,32'h12345678);
            write(RAM+4*1024*1024,32'h76543210);
            read(RAM,value);
            if (value !== 32'h12345678) $fatal(1,"RAM bit 22 alias");
            read(RAM+4*1024*1024,value);
            if (value !== 32'h76543210) $fatal(1,"RAM upper word");
            write(RAM+5*1024*1024-4,32'h11223344);
            write(RAM+5*1024*1024-4,32'hdeadbeef,4'b1001,0,1);
            read(RAM+5*1024*1024-4,value);
            if (value !== 32'hde2233ef) $fatal(1,"byte enables");
            read(RAM+1,value,1);
            write(RAM+5*1024*1024,0,15,1);
            read(RAM,value);
            if (value !== 32'h12345678) $fatal(1,"RAM alias");
            write(0,1,0,1);
            write(0,1,1,1);
            write(0,1,7,1);
            read(4,value);
            if (value !== 0) $fatal(1,"partial start changed state");
            execute("add",0);
            execute("mul",1);
            execute("add",0,1);
            $display("PASS: V80 application host interface");
        end
        $finish;
    end
endmodule
