// Feed the GNU assembler's actual instruction words to the pinned decoder.
module decoder_tb;
    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;
    core_v_xif #(.X_RFR_WIDTH(64), .X_RFW_WIDTH(64), .X_MEM_WIDTH(64)) xif();
    logic valid;
    logic [4:0] rd, rs1, rs2;
    logic [6:0] funct7;
    logic [63:0] reg1, reg2, addr, scalar;
    ma_pkg::funct3_op_t funct3;
    ma_pkg::operation_t op;
    ma_decoder #(.ADDR_WIDTH(64)) dut (
        .clk, .rst_n, .instr_if(xif), .registers_if(xif), .commit_if(xif),
        .result_if(xif), .ready(1'b1), .valid, .op, .funct3, .funct7,
        .rd, .rs1, .rs2, .addr, .scalar, .reg1, .reg2
    );

    // Reset per vector: measure decode and operand delivery in isolation.
    task automatic check_word(input logic [31:0] word, input logic accept,
                              input logic [1:0] reads);
        @(negedge clk);
        rst_n = 0;
        xif.issue_valid = 0;
        xif.register_valid = 0;
        xif.commit_valid = 0;
        xif.issue_req = '0;
        xif.register = '0;
        xif.commit = '0;
        xif.result_ready = 1;
        @(negedge clk);
        rst_n = 1;
        xif.issue_valid = 1;
        xif.issue_req.instr = word;
        @(negedge clk);
        if (!xif.issue_ready || xif.issue_resp.accept !== accept)
            $fatal(1, "unexpected issue response for %08x", word);
        if (accept) begin
            if (xif.issue_resp.register_read !== reads || xif.issue_resp.writeback)
                $fatal(1, "wrong XIF register request for %08x", word);
            xif.register_valid = 1;
            xif.register.rs_valid = reads;
            xif.register.rs[0] = 64'h4_0000_1000;
            xif.register.rs[1] = 64'h1_0000_0020;
            xif.commit_valid = 1;
            @(negedge clk);
            xif.issue_valid = 0;
            xif.register_valid = 0;
            xif.commit_valid = 0;
            @(negedge clk);
            if (!valid || rd !== 5'd7 || rs1 !== 5'd11 ||
                funct3 !== word[14:12] || funct7 !== word[31:25])
                $fatal(1, "incorrect decoded fields for %08x", word);
            if (reads == 1) begin
                if (addr !== 64'h4_0000_1000 + {{52{word[31]}},word[31:20]})
                    $fatal(1, "incorrect DMA address for %08x", word);
            end else if (rs2 !== 5'd19 || op !== word[31:25])
                $fatal(1, "incorrect operation or rs2 for %08x", word);
            if ((reads[0] && reg1 !== 64'h4_0000_1000) ||
                (reads[1] && scalar !== 64'h1_0000_0020))
                $fatal(1, "incorrect scalar operand for %08x", word);
        end
    endtask

    initial begin
        `include "vectors.svh"
        $display("PASS: decoder vectors");
        $finish;
    end
endmodule
