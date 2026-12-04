// =============================================================================
// tb_sha256_error_cases  (simulation only)
// -----------------------------------------------------------------------------
// Directed protocol tests for sha256_file_integrity_top:
//   Test 1: "abc" with an illegal empty beat (TKEEP=0, TLAST=0) in the middle
//           and a start pulse while busy.
//           Expect: digest = SHA-256("abc"), match = 1, error = 3'b101
//           (error[2] start-while-busy, error[0] illegal TKEEP); the illegal
//           beat is consumed and dropped, the second start is ignored.
//   Test 2: empty file (single beat TKEEP=0, TLAST=1).
//           Expect: digest = SHA-256(""), match = 1, error = 3'b000
//           (errors are cleared by the next accepted start).
// Prints "ALL ERROR-CASE TESTS PASSED" on success. Plain Verilog-2005.
// =============================================================================
`timescale 1ns/1ps
module tb_sha256_error_cases;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg          rst = 1'b1, start = 1'b0, tkeep = 1'b1, tlast = 1'b0, tvalid = 1'b0;
    reg  [7:0]   tdata = 8'd0;
    reg  [255:0] ref_digest = 256'd0;
    wire         tready, done, match, busy;
    wire [255:0] digest;
    wire [2:0]   error;

    localparam [255:0] H_ABC   = 256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;
    localparam [255:0] H_EMPTY = 256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855;

    sha256_file_integrity_top dut (
        .clk(clk), .rst(rst), .start(start), .ref_digest(ref_digest),
        .s_axis_tdata(tdata), .s_axis_tkeep(tkeep), .s_axis_tlast(tlast), .s_axis_tvalid(tvalid),
        .s_axis_tready(tready), .digest(digest), .done(done), .match(match), .busy(busy), .error(error)
    );

    integer errors = 0;

    task beat(input [7:0] d, input k, input l);
        begin
            tdata <= d; tkeep <= k; tlast <= l; tvalid <= 1'b1;
            @(posedge clk);
            while (!tready) @(posedge clk);
            tvalid <= 1'b0; tlast <= 1'b0; tkeep <= 1'b1;
        end
    endtask

    task check(input [8*24-1:0] name, input [255:0] exp_d, input exp_m, input [2:0] exp_e);
        begin
            $display("%0s: digest=%h match=%0d error=%b", name, digest, match, error);
            if (digest !== exp_d || match !== exp_m || error !== exp_e) begin
                $display("FAIL %0s: expected match=%0d error=%b", name, exp_m, exp_e);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_sha256_error_cases.vcd");
            $dumpvars(0, tb_sha256_error_cases);
        end
        repeat (3) @(posedge clk); rst <= 1'b0; @(posedge clk);

        // ---- test 1 ----
        ref_digest <= H_ABC;
        start <= 1'b1; @(posedge clk); start <= 1'b0;
        beat("a", 1'b1, 1'b0);
        beat("b", 1'b1, 1'b0);
        beat(8'h00, 1'b0, 1'b0);                 // illegal: TKEEP=0 without TLAST
        start <= 1'b1; @(posedge clk); start <= 1'b0;   // start while busy
        beat("c", 1'b1, 1'b1);
        @(posedge done); @(posedge clk);
        check("abc + protocol errors", H_ABC, 1'b1, 3'b101);
        repeat (3) @(posedge clk);

        // ---- test 2 ----
        ref_digest <= H_EMPTY;
        start <= 1'b1; @(posedge clk); start <= 1'b0;
        beat(8'h00, 1'b0, 1'b1);                 // empty file
        @(posedge done); @(posedge clk);
        check("empty file", H_EMPTY, 1'b1, 3'b000);

        if (errors == 0) $display("ALL ERROR-CASE TESTS PASSED");
        else             $display("ERROR-CASE TESTS FAILED (%0d)", errors);
        repeat (3) @(posedge clk);
        $finish;
    end
endmodule
