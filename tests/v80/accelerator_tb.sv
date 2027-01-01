// One outstanding XIF command. All stimulus changes on falling clock edges.
module accelerator_tb;
    logic clk = 0, clk_2x = 0, rst_n = 0;
    always #10 clk = ~clk;
    always #5 clk_2x = ~clk_2x;
    core_v_xif #(.X_RFR_WIDTH(64), .X_RFW_WIDTH(64), .X_MEM_WIDTH(64), .X_ID_WIDTH(3)) xif();
    AXI_BUS #(.AXI_ADDR_WIDTH(64), .AXI_DATA_WIDTH(256),
              .AXI_ID_WIDTH(4), .AXI_USER_WIDTH(4)) axi();
    matrix_accelerator dut (
        .clk, .clk_2x, .rst_n, .instr_if(xif), .registers_if(xif), .commit_if(xif),
        .result_if(xif), .aclk(clk), .arst_n(rst_n), .axi
    );

    localparam logic [63:0] BASE = 64'h4_0000_0140;
    int issued = 0, reads = 0, writes = 0, responses = 0;
    bit stalled, split, early, pattern;
    logic [31:0] active_word;
    localparam logic [63:0] CROSSING = 64'h4_0000_0f80;
    int completed_reads = 0, outstanding_writes = 0;

    // Sample actual handshakes independently from the stimulus tasks.
    always @(posedge clk) if (rst_n) begin
        if (axi.r_valid && axi.r_ready && axi.r_last) completed_reads++;
        if (axi.aw_valid && axi.aw_ready) outstanding_writes++;
        if (axi.b_valid && axi.b_ready) outstanding_writes--;
        if (xif.result_valid && active_word[14:12] == 2 && completed_reads != issued-5)
            $fatal(1,"load retired before RLAST");
        if (xif.result_valid && active_word[14:12] == 3 &&
            (outstanding_writes != 0 || responses != (issued == 9 ? 1 : 2)*(split ? 2 : 1)))
            $fatal(1,"store retired before final write response");
    end

    assert property (@(posedge clk) disable iff (!rst_n)
        axi.aw_valid && !axi.aw_ready |=> axi.aw_valid &&
        $stable({axi.aw_addr,axi.aw_len,axi.aw_size,axi.aw_burst,axi.aw_id}));
    assert property (@(posedge clk) disable iff (!rst_n)
        axi.ar_valid && !axi.ar_ready |=> axi.ar_valid &&
        $stable({axi.ar_addr,axi.ar_len,axi.ar_size,axi.ar_burst,axi.ar_id}));
    assert property (@(posedge clk) disable iff (!rst_n)
        axi.w_valid && !axi.w_ready |=> axi.w_valid &&
        $stable({axi.w_data,axi.w_last,axi.w_strb}));
    assert property (@(posedge clk) disable iff (!rst_n)
        xif.result_valid && !xif.result_ready |=> xif.result_valid && $stable(xif.result));

    function automatic int lhs(input int i);
        if (pattern) return (i*i+17*i+9)%113 - 57;
        return 3*i - 97;
    endfunction

    function automatic int rhs(input int i);
        if (pattern) return (3*i*i+7*i+11)%127 - 64;
        return 29 - i;
    endfunction

    function automatic int expected(input int i, input bit multiply);
        int sum;
        if (!multiply) return pattern ? lhs(i)+rhs(i) : 2*i - 68;
        sum = 0;
        for (int k = 0; k < 8; k++)
            sum += lhs((i/8)*8+k) * rhs(8*k+i%8);
        return sum;
    endfunction

    task automatic issue(input logic [31:0] word, input logic [1:0] mask,
                         input logic [63:0] a, b);
        logic [2:0] id;
        id = 3'(issued);
        active_word = word;
        xif.issue_req.instr = word;
        xif.issue_req.id = id;
        xif.issue_valid = 1;
        // The pinned CVA6 drives register_valid with issue_valid.
        xif.register_valid = 1;
        xif.register.id = id;
        xif.register.rs_valid = mask;
        xif.register.rs[0] = a;
        xif.register.rs[1] = b;
        while (!xif.issue_ready) @(negedge clk);
        if (!xif.issue_resp.accept || xif.issue_resp.register_read !== mask)
            $fatal(1,"XIF issue failed for %h",word);
        xif.commit_valid = 1;
        xif.commit.id = id;
        @(negedge clk);
        xif.issue_valid = 0;
        xif.register_valid = 0;
        xif.commit_valid = 0;
        while (!xif.result_valid) @(negedge clk);
        // Hold the next issue request through the first result's stall.
        if (stalled && issued == 0) begin
            xif.issue_valid = 1;
            xif.issue_req.instr = 32'h08f780ab;
            xif.issue_req.id = 1;
            xif.register_valid = 1;
            xif.register.id = 1;
        end
        if (stalled) repeat (3) @(negedge clk);
        if (!xif.result_valid || xif.result.id !== id || xif.result.we)
            $fatal(1,"bad XIF completion for %h",word);
        xif.result_ready = 1;
        @(negedge clk);
        xif.result_ready = 0;
        if (xif.result_valid) $fatal(1,"duplicate XIF result");
        issued++;
    endtask

    task automatic supply(input bit second);
        while (!axi.ar_valid) @(negedge clk);
        if (stalled) repeat (3) @(negedge clk);
        if (!axi.ar_valid || axi.ar_addr !== BASE + (second ? 256 : 0) ||
            axi.ar_len != 7 || axi.ar_size != 5 || axi.ar_burst != 1 || axi.ar_id != 0)
            $fatal(1,"unexpected read burst at %h",axi.ar_addr);
        axi.ar_ready = 1;
        @(negedge clk);
        axi.ar_ready = 0;
        for (int beat = 0; beat < 8; beat++) begin
            if (stalled && beat%2 == 0) repeat (2) @(negedge clk);
            for (int k = 0; k < 8; k++)
                axi.r_data[32*k+:32] = second ? rhs(8*beat+k) : lhs(8*beat+k);
            axi.r_valid = 1;
            axi.r_last = beat == 7;
            do @(posedge clk); while (!axi.r_ready);
            @(negedge clk);
            axi.r_valid = 0;
            reads++;
        end
    endtask

    task automatic address(input logic [63:0] addr, input bit previous_response);
        while (!axi.aw_valid) @(negedge clk);
        if (stalled) repeat (3) @(negedge clk);
        if (!axi.aw_valid || axi.aw_addr !== addr || axi.aw_len != (split ? 3 : 7) ||
            axi.aw_size != 5 || axi.aw_burst != 1 || axi.aw_id != 0)
            $fatal(1,"unexpected write burst at %h",axi.aw_addr);
        axi.aw_ready = 1;
        axi.b_valid = previous_response;
        @(posedge clk);
        if (previous_response && !axi.b_ready) $fatal(1,"missing simultaneous AW/B");
        @(negedge clk);
        axi.aw_ready = 0;
        axi.b_valid = 0;
        if (previous_response) responses++;
    endtask

    task automatic collect(input bit multiply);
        if (!early) address(split ? CROSSING : BASE + 512,0);
        for (int beat = 0; beat < 8; beat++) begin
            if (split && beat == 4) address(CROSSING+128,1);
            while (!axi.w_valid) @(negedge clk);
            if (stalled) repeat (2) @(negedge clk);
            if (!axi.w_valid || axi.w_last !== (beat == 7 || (split && beat == 3)) ||
                axi.w_strb !== '1)
                $fatal(1,"write framing error at beat %0d",beat);
            for (int k = 0; k < 8; k++)
                if (axi.w_data[32*k+:32] !== expected(8*beat+k,multiply))
                    $fatal(1,"mul=%b index=%0d got %0d expected %0d",multiply,8*beat+k,
                           $signed(axi.w_data[32*k+:32]),expected(8*beat+k,multiply));
            axi.w_ready = 1;
            @(negedge clk);
            axi.w_ready = 0;
            writes++;
        end
        if (early) address(BASE+512,0);
        if (stalled) repeat (12) @(negedge clk);
        axi.b_valid = 1;
        do @(posedge clk); while (!axi.b_ready);
        @(negedge clk);
        axi.b_valid = 0;
        responses++;
    endtask

    initial begin
        repeat (3000) @(posedge clk);
        $fatal(1,"timeout: issued=%0d word=%h R=%0d W=%0d B=%0d",
               issued,active_word,reads,writes,responses);
    end

    initial begin
        xif.issue_valid = 0;
        xif.register_valid = 0;
        xif.commit_valid = 0;
        xif.issue_req = '0;
        xif.register = '0;
        xif.commit = '0;
        xif.result_ready = 0;
        axi.ar_ready = 0;
        axi.aw_ready = 0;
        axi.w_ready = 0;
        axi.r_valid = 0;
        axi.r_last = 0;
        axi.r_resp = 0;
        axi.r_id = 0;
        axi.r_user = 0;
        axi.r_data = 0;
        axi.b_valid = 0;
        axi.b_resp = 0;
        axi.b_id = 0;
        axi.b_user = 0;
        stalled = $test$plusargs("stall");
        split = $test$plusargs("split");
        early = $test$plusargs("early");
        // The firmware pair has a constant second product column. This
        // second pair has 64 distinct dot products to expose stale lanes.
        pattern = $test$plusargs("pattern");
        repeat (5) @(negedge clk);
        rst_n = 1;
        // Replay the ten custom words from add.dump with their scalar operands.
        issue(32'h08f7802b,3,8,8);
        issue(32'h08f780ab,3,8,8);
        issue(32'h08f7812b,3,8,8);
        issue(32'h00e7102b,3,0,0);
        issue(32'h00f710ab,3,0,512);
        issue(32'h00f7912b,3,512,512);
        fork
            begin issue(32'h0003202b,1,BASE,0); end
            begin supply(0); end
        join
        fork
            begin issue(32'h100320ab,1,BASE,0); end
            begin supply(1); end
        join
        for (int mul = 0; mul < 2; mul++) begin
            issue(mul == 0 ? 32'h0210412b : 32'h2010412b,0,0,0);
            fork
                begin issue(32'h2003312b,1,split ? CROSSING-512 : BASE,0); end
                begin collect(mul == 1); end
            join
        end
        if (issued != 12 || reads != 16 || writes != 16 || responses != (split ? 4 : 2))
            $fatal(1,"incomplete workload");
        $display("PASS: accelerator pattern=%b stall=%b split=%b early=%b, 64 sums, 64 products, R=%0d W=%0d B=%0d",
                 pattern,stalled,split,early,reads,writes,responses);
        $finish;
    end
endmodule
