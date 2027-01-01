`include "soc_parameters.svh"

// Only drive reset, clocks and the idle UART. CVA6 supplies all XIF traffic.
module boot_tb;
    logic clk = 0, clk_2x = 0, rst_n = 0;
    always #10 clk = ~clk;
    always #5 clk_2x = ~clk_2x;
    matrix_accelerator_soc dut(.clk, .clk_2x, .rst_n, .rx(1'b1), .tx());

    int cycles, issued, completed, result_row, loaded;
    bit booted, status_written, stopped;
    logic [2:0] pending_id;
    bit trapped;
    localparam logic [31:0] EXPECTED [10] = '{
        32'h08f7802b, 32'h08f780ab, 32'h08f7812b,
        32'h00e7102b, 32'h00f710ab, 32'h00f7912b,
        32'h0003202b, 32'h100320ab, 32'h0210412b, 32'h2003312b
    };

    initial begin
        string image;
        int rows;
        if (!$value$plusargs("image=%s", image) ||
            !$value$plusargs("rows=%d", rows) ||
            !$value$plusargs("result_row=%d", result_row) ||
            rows <= 0 || result_row < rows || result_row > 163840-8)
            $fatal(1, "invalid image or result extent");
        // tc_sram seeds init_val at time zero and copies it on reset clocks.
        repeat (2) @(negedge clk);
        $readmemh(image, dut.i_ram.i_dram.init_val, 0, rows-1);
        repeat (4) @(negedge clk);
        rst_n = 1;
    end

    always @(posedge clk) if (rst_n) begin
        cycles++;
        if (cycles >= 100000)
            $fatal(1, "boot timeout pc=%h issue=%0d result=%0d status=%b",
                   dut.i_core.i_cva6_core.pc_commit, issued, completed, status_written);
        if (!booted && dut.i_core.i_cva6_core.commit_ack[0]) begin
            if (dut.i_core.i_cva6_core.pc_commit !== `SOC_RAM_BASE)
                $fatal(1, "unexpected first PC %h", dut.i_core.i_cva6_core.pc_commit);
            booted = 1;
            $display("CVA6 first commit pc=%h cycle=%0d", `SOC_RAM_BASE, cycles);
        end
        if (dut.i_core.i_cva6_core.ex_commit.valid) begin
            trapped = 1;
            $display("exception pc=%h cause=%h", dut.i_core.i_cva6_core.pc_commit,
                     dut.i_core.i_cva6_core.ex_commit.cause);
        end
        // The only scalar loads in add.elf are the readback loop's signed LW.
        // Inspect both retirement slots, in order, independently of RAM.
        for (int port = 0; port < $bits(dut.i_core.i_cva6_core.commit_ack); port++) begin
            if (dut.i_core.i_cva6_core.commit_ack[port] &&
                dut.i_core.i_cva6_core.commit_instr_id_commit[port].fu == ariane_pkg::LOAD) begin
                if (completed != 10 || loaded >= 64 ||
                    dut.i_core.i_cva6_core.commit_instr_id_commit[port].result !==
                    64'(2*loaded-68))
                    $fatal(1, "wrong CPU readback index=%0d value=%h completed=%0d", loaded,
                           dut.i_core.i_cva6_core.commit_instr_id_commit[port].result, completed);
                loaded++;
            end
        end
        if (dut.i_core.xif.result_valid && dut.i_core.xif.result_ready) begin
            if (completed >= issued || dut.i_core.xif.result.id !== pending_id)
                $fatal(1, "unexpected XIF result");
            completed++;
        end
        if (dut.i_core.xif.issue_valid && dut.i_core.xif.issue_ready &&
            dut.i_core.xif.issue_resp.accept) begin
            if (issued >= 10 || issued != completed ||
                dut.i_core.xif.issue_req.instr !== EXPECTED[issued])
                $fatal(1, "unexpected XIF issue %0d: %h", issued, dut.i_core.xif.issue_req.instr);
            pending_id = dut.i_core.xif.issue_req.id;
            $display("XIF %h id=%0d cycle=%0d", EXPECTED[issued], pending_id, cycles);
            issued++;
        end
        if (dut.i_ctrl_regs.wr_active_o[0]) begin
            if (!status_written) $fatal(1, "stop before status");
            stopped = 1;
        end
        if (dut.i_ctrl_regs.wr_active_o[2]) status_written = 1;
    end

    // Sample the updated register and actual SRAM array after the write edge.
    always @(negedge clk) if (stopped) begin
        if (dut.ctrl_out[0] !== 8'hff || dut.ctrl_out[2] !== 0)
            $fatal(1, "firmware status=%02h stop=%02h", dut.ctrl_out[2], dut.ctrl_out[0]);
        if (!booted || trapped || issued != 10 || completed != 10 || loaded != 64)
            $fatal(1, "incomplete execution: XIF=%0d CPU loads=%0d", completed, loaded);
        for (int i = 0; i < 64; i++) begin
            int value;
            value = dut.i_ram.i_dram.sram[result_row+i/8][32*(i%8)+:32];
            if (value !== 2*i-68)
                $fatal(1, "RAM[%0d]=%0d expected %0d", i, value, 2*i-68);
        end
        $display("PASS: CVA6 status=00 stop=ff XIF=10 CPU=64 RAM=64 cycles=%0d", cycles);
        $finish;
    end
endmodule
