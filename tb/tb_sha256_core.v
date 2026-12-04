// =============================================================================
// tb_sha256_core  (simulation only)
// -----------------------------------------------------------------------------
// Unit test of sha256_core in isolation. The testbench plays the role of
// message_buffer + block_controller with a behavioural single-bank buffer that
// is filled with the FIPS-padded words produced by python (<name>.pad), so the
// core is checked independently of the RTL padding engine.
// Checks: digest == hashlib reference (all 256 bits), exactly one msg_final
// per message, 68 cycles between consecutive block releases is NOT required
// here (single bank), but each block must take exactly 68 cycles P0..UPD.
// Plain Verilog-2005 (iverilog -g2005).
// =============================================================================
`timescale 1ns/1ps
module tb_sha256_core;
    parameter PRECOMPUTE = 1;
    parameter ROM_STYLE  = "distributed";
    parameter VEC_DIR    = "vectors";
    parameter MAXW       = 4096;

    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg rst = 1'b1;

    reg         msg_init = 1'b0, blk_avail = 1'b0, blk_last = 1'b0;
    wire        blk_release, msg_final, mb_rd_en, core_busy;
    wire [3:0]  mb_rd_addr;
    reg  [31:0] mb_q;
    wire [255:0] digest;

    sha256_core #(.PRECOMPUTE(PRECOMPUTE), .ROM_STYLE(ROM_STYLE)) dut (
        .clk(clk), .rst(rst), .msg_init(msg_init),
        .blk_avail(blk_avail), .blk_avail_next(1'b0),
        .blk_last(blk_last),
        .blk_release(blk_release), .msg_final(msg_final),
        .mb_rd_en(mb_rd_en), .mb_rd_addr(mb_rd_addr), .mb_rd_data(mb_q),
        .digest(digest), .core_busy(core_busy)
    );

    // behavioural block buffer, registered read like the real message_buffer
    reg [31:0] bank [0:15];
    always @(posedge clk) if (mb_rd_en) mb_q <= bank[mb_rd_addr];

    reg [31:0]  words [0:MAXW-1];
    reg [8*64-1:0] name, hexf;
    reg [8*256-1:0] path;
    reg [255:0] ref_hex;
    integer fd, rc, len, expm, nblk, b, i, errors, ntests, cyc, finals;

    always @(posedge clk) if (!rst && msg_final) finals = finals + 1;

    initial begin
        errors = 0; ntests = 0; finals = 0;
        repeat (4) @(posedge clk);
        rst <= 1'b0;
        $sformat(path, "%0s/manifest.txt", VEC_DIR);
        fd = $fopen(path, "r");
        if (fd == 0) begin $display("FATAL: no manifest"); $finish; end
        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%s %d %s %h %d\n", name, len, hexf, ref_hex, expm);
            if (rc == 5 && expm == 1) begin
                ntests = ntests + 1;
                nblk = (len + 8) / 64 + 1;
                $sformat(path, "%0s/%0s.pad", VEC_DIR, name);
                $readmemh(path, words, 0, 16 * nblk - 1);
                msg_init <= 1'b1; @(posedge clk); msg_init <= 1'b0;   // H <= IV
                for (b = 0; b < nblk; b = b + 1) begin
                    for (i = 0; i < 16; i = i + 1) bank[i] = words[16 * b + i];
                    blk_last  <= (b == nblk - 1);
                    blk_avail <= 1'b1;
                    cyc = 0;
                    @(posedge clk);
                    while (!blk_release) begin @(posedge clk); cyc = cyc + 1; end
                    blk_avail <= 1'b0;
                    if (cyc != 68) begin
                        $display("ERROR %0s block %0d took %0d cycles (expected 68)", name, b, cyc);
                        errors = errors + 1;
                    end
                    @(posedge clk);
                end
                @(posedge clk);
                if (digest !== ref_hex) begin
                    $display("FAIL %0s digest=%h", name, digest); errors = errors + 1;
                end
                if (finals != ntests) begin
                    $display("FAIL %0s msg_final count %0d", name, finals); errors = errors + 1;
                end
            end
        end
        $display("CORE SUMMARY tests=%0d errors=%0d", ntests, errors);
        if (errors == 0) $display("ALL CORE TESTS PASSED"); else $display("CORE TESTS FAILED");
        $finish;
    end
endmodule
