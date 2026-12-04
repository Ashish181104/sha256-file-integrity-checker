// =============================================================================
// tb_sha256_hash_datapath  (simulation only, plain Verilog-2005)
// -----------------------------------------------------------------------------
// Unit test of the three SHA-256 arithmetic modules, before any control logic:
//   sha256_constants_rom      K[t]
//   sha256_message_schedule   16 words -> W[0..63] (16-word window)
//   sha256_round_function     Sigma/Ch/Maj, T1, T2 -> new a, new e
// The testbench itself plays the remaining parts: it sequences the 64 rounds,
// holds a..h and H0..H7, loads the IV and does the feed-forward. Message
// blocks come from Python (<name>.pad, already padded), so padding is not
// involved. Checks: every digest == hashlib reference; round 0 of "abc" ==
// the FIPS 180-4 example (a = 5d6aebcd, e = fa2a4622).
// =============================================================================
`timescale 1ns/1ps
module tb_sha256_hash_datapath;
    parameter VEC_DIR = "vectors";
    parameter MAXW    = 4096;

    reg clk = 1'b0;
    always #5 clk = ~clk;

    // ---------------- module 1: constants ROM ----------------
    reg        k_en = 1'b0;
    reg  [5:0] k_addr = 6'd0;
    wire [31:0] k_q;
    sha256_constants_rom #(.ROM_STYLE("distributed")) u_rom (
        .clk(clk), .en(k_en), .addr(k_addr), .k_q(k_q));

    // ---------------- module 2: message schedule ----------------
    reg        ws_en = 1'b0, ws_ld = 1'b0;
    reg [31:0] ws_msg = 32'd0;
    reg [3:0]  ws_waddr = 4'd0, ws_rm5 = 4'd0, ws_rm13 = 4'd0;
    wire [31:0] w0, w1;
    sha256_message_schedule u_sched (
        .clk(clk), .en(ws_en), .ld_msg(ws_ld), .msg_word(ws_msg),
        .waddr(ws_waddr), .raddr_m5(ws_rm5), .raddr_m13(ws_rm13),
        .w0(w0), .w1(w1));

    // ---------------- module 3: round function (textbook form) ----------------
    reg  [31:0] a, b, c, d, e, f, g, h;
    wire [31:0] a_new, e_new;
    sha256_round_function #(.PRECOMPUTE(0)) u_round (
        .a(a), .b(b), .c(c), .d(d), .e(e), .f(f), .g(g), .h(h),
        .k_t(k_q), .w_t(w0), .p_t(32'd0),
        .a_new(a_new), .e_new(e_new));

    // ---------------- testbench plays: a..h registers and H0..H7 ----------------
    reg [31:0] H [0:7];
    reg        load = 1'b0, rnd = 1'b0;
    always @(posedge clk) begin
        if (load)     {a, b, c, d, e, f, g, h} <= {H[0], H[1], H[2], H[3], H[4], H[5], H[6], H[7]};
        else if (rnd) {a, b, c, d, e, f, g, h} <= {a_new, a, b, c, e_new, e, f, g};
    end

    // ---------------- stimulus ----------------
    reg [31:0]      words [0:MAXW-1];
    reg [8*64-1:0]  name, hexf;
    reg [8*256-1:0] path;
    reg [255:0]     ref_hex, digest;
    integer fd, rc, len, expm, nblk, blk, t, i, ntests, npass, errors;

    task run_block(input integer base, input integer show);
        begin
            // P1: message word 0 into ring slot 0
            @(negedge clk); ws_en = 1; ws_ld = 1; ws_msg = words[base]; ws_waddr = 0;
                            k_en = 0; load = 0; rnd = 0;
            // P2: word 1 into slot 1, request K[0], load a..h <= H
            @(negedge clk); ws_msg = words[base + 1]; ws_waddr = 1;
                            k_en = 1; k_addr = 6'd0; load = 1;
            // 64 rounds: round t uses W[t] (w0) and K[t] (k_q); schedule makes W[t+2]
            for (t = 0; t < 64; t = t + 1) begin
                @(negedge clk);
                load = 0; rnd = 1;
                ws_ld    = (t <= 13);
                ws_msg   = (t <= 13) ? words[base + t + 2] : 32'd0;
                ws_waddr = (t + 2)  % 16;
                ws_rm5   = (t + 11) % 16;           // W[t-5]
                ws_rm13  = (t + 3)  % 16;           // W[t-13]
                k_addr   = t + 1;                   // K[t+1] ready next cycle
                if (show && t == 1)
                    $display("  round 0 result: a=%h e=%h  (FIPS example: a=5d6aebcd e=fa2a4622)", a, e);
            end
            @(negedge clk); rnd = 0; ws_en = 0; k_en = 0;
            // feed-forward: H_i <= H_i + (a..h)_i
            H[0] = H[0] + a; H[1] = H[1] + b; H[2] = H[2] + c; H[3] = H[3] + d;
            H[4] = H[4] + e; H[5] = H[5] + f; H[6] = H[6] + g; H[7] = H[7] + h;
        end
    endtask

    initial begin
        ntests = 0; npass = 0; errors = 0;
        $sformat(path, "%0s/manifest.txt", VEC_DIR);
        fd = $fopen(path, "r");
        if (fd == 0) begin $display("FATAL: cannot open %0s", path); $finish; end
        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%s %d %s %h %d\n", name, len, hexf, ref_hex, expm);
            if (rc == 5 && expm == 1) begin
                ntests = ntests + 1;
                nblk = (len + 8) / 64 + 1;
                $sformat(path, "%0s/%0s.pad", VEC_DIR, name);
                $readmemh(path, words, 0, 16 * nblk - 1);
                // IV: square roots of the first 8 primes
                H[0] = 32'h6a09e667; H[1] = 32'hbb67ae85; H[2] = 32'h3c6ef372; H[3] = 32'ha54ff53a;
                H[4] = 32'h510e527f; H[5] = 32'h9b05688c; H[6] = 32'h1f83d9ab; H[7] = 32'h5be0cd19;
                if (name == "nist_abc") $display("nist_abc:");
                for (blk = 0; blk < nblk; blk = blk + 1)
                    run_block(16 * blk, (name == "nist_abc") && (blk == 0));
                digest = {H[0], H[1], H[2], H[3], H[4], H[5], H[6], H[7]};
                if (digest === ref_hex) npass = npass + 1;
                else begin errors = errors + 1; $display("FAIL %0s got %h", name, digest); end
                $display("DATAPATH %0s blocks=%0d digest=%h %0s", name, nblk, digest,
                         (digest === ref_hex) ? "OK" : "WRONG");
            end
        end
        $display("DATAPATH SUMMARY tests=%0d pass=%0d errors=%0d", ntests, npass, errors);
        if (errors == 0 && npass == ntests) $display("ALL DATAPATH TESTS PASSED");
        else                                $display("DATAPATH TESTS FAILED");
        $finish;
    end
endmodule
