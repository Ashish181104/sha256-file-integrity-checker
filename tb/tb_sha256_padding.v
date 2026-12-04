// =============================================================================
// tb_sha256_padding  (simulation only)
// -----------------------------------------------------------------------------
// Unit test of sha256_padding_engine. The testbench acts as the block
// controller: it captures every buffer word write, randomly withholds
// wr_ready (bank busy) and checks, per vector:
//   * captured words == python FIPS-padded words (<name>.pad), in order
//   * commit count == number of blocks; commit_last only on the final block
//   * words of one block are written at word indices 0..15 exactly once
// Plain Verilog-2005 (iverilog -g2005).
// =============================================================================
`timescale 1ns/1ps
module tb_sha256_padding;
    parameter VEC_DIR = "vectors";
    parameter MAXLEN  = 8192;
    parameter STALL_PCT = 30;

    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg rst = 1'b1;

    reg        msg_start = 1'b0;
    reg        in_valid = 1'b0, in_keep = 1'b0, in_last = 1'b0;
    reg  [7:0] in_data = 8'd0;
    wire       in_ready, len_full, buf_we, commit, commit_last, pad_busy;
    wire [3:0] buf_word;
    wire [31:0] buf_wdata;
    reg        wr_ready = 1'b1;

    sha256_padding_engine #(.LEN_W(32)) dut (
        .clk(clk), .rst(rst), .msg_start(msg_start),
        .in_valid(in_valid), .in_keep(in_keep), .in_last(in_last), .in_data(in_data),
        .in_ready(in_ready), .len_full(len_full),
        .wr_ready(wr_ready), .buf_we(buf_we), .buf_word(buf_word), .buf_wdata(buf_wdata),
        .commit(commit), .commit_last(commit_last),
        .pad_busy(pad_busy)
    );

    integer seed = 32'h1234;
    // random bank-busy stalls
    always @(posedge clk) wr_ready <= (($random(seed) & 32'h7fffffff) % 100) >= STALL_PCT;

    // capture
    reg [31:0] cap [0:MAXLEN];
    integer ncap, ncommit, nlast, errors, expect_word;
    always @(posedge clk) begin
        if (!rst && buf_we) begin
            if (buf_word != expect_word[3:0]) begin
                $display("ERROR word index %0d expected %0d", buf_word, expect_word[3:0]);
                errors = errors + 1;
            end
            cap[ncap] = buf_wdata; ncap = ncap + 1; expect_word = expect_word + 1;
        end
        if (!rst && commit) begin
            ncommit = ncommit + 1;
            if (commit_last)  nlast  = nlast + 1;
        end
    end

    reg [7:0]  mem [0:MAXLEN-1];
    reg [31:0] padw [0:MAXLEN];
    reg [8*64-1:0] name, hexf;
    reg [8*256-1:0] path;
    reg [255:0] ref_hex;
    integer fd, rc, len, expm, i, nblk, ntests;

    initial begin
        errors = 0; ntests = 0;
        repeat (4) @(posedge clk);
        rst <= 1'b0;
        $sformat(path, "%0s/manifest.txt", VEC_DIR);
        fd = $fopen(path, "r");
        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%s %d %s %h %d\n", name, len, hexf, ref_hex, expm);
            if (rc == 5) begin
                ntests = ntests + 1;
                nblk = (len + 8) / 64 + 1;
                $sformat(path, "%0s/%0s", VEC_DIR, hexf);
                if (len > 0) $readmemh(path, mem, 0, len - 1);
                $sformat(path, "%0s/%0s.pad", VEC_DIR, name);
                $readmemh(path, padw, 0, 16 * nblk - 1);
                ncap = 0; ncommit = 0; nlast = 0; expect_word = 0;
                msg_start <= 1'b1; @(posedge clk); msg_start <= 1'b0;
                if (len == 0) begin
                    in_valid <= 1'b1; in_keep <= 1'b0; in_last <= 1'b1;
                    @(posedge clk); while (!in_ready) @(posedge clk);
                    in_valid <= 1'b0; in_last <= 1'b0;
                end else for (i = 0; i < len; i = i + 1) begin
                    in_valid <= 1'b1; in_keep <= 1'b1; in_data <= mem[i]; in_last <= (i == len - 1);
                    @(posedge clk); while (!in_ready) @(posedge clk);
                    in_valid <= 1'b0; in_last <= 1'b0;
                end
                while (pad_busy) @(posedge clk);
                repeat (3) @(posedge clk);
                if (ncommit != nblk || nlast != 1 || ncap != 16 * nblk) begin
                    $display("FAIL %0s commits=%0d/%0d last=%0d words=%0d",
                             name, ncommit, nblk, nlast, ncap);
                    errors = errors + 1;
                end
                for (i = 0; i < 16 * nblk; i = i + 1)
                    if (cap[i] !== padw[i]) begin
                        if (errors < 20) $display("FAIL %0s word %0d got %h exp %h", name, i, cap[i], padw[i]);
                        errors = errors + 1;
                    end
            end
        end
        $display("PADDING SUMMARY tests=%0d errors=%0d", ntests, errors);
        if (errors == 0) $display("ALL PADDING TESTS PASSED"); else $display("PADDING TESTS FAILED");
        $finish;
    end
endmodule
