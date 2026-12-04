// =============================================================================
// tb_sha256_view  (simulation only)
// -----------------------------------------------------------------------------
// Clean viewing top for Vivado. It runs the ORIGINAL testbench
// (tb_sha256_file_integrity) unchanged as instance u_tb, and shows only the
// important results at the top level, so the wave window opens with these
// signals instead of every testbench variable.
// No design or testbench logic is changed: all checks, RESULT lines and
// "ALL TESTS PASSED" still come from the original testbench.
// Set THIS module as the simulation top. Plain Verilog-2005.
// =============================================================================
`timescale 1ns/1ps
module tb_sha256_view;
    parameter VEC_DIR = "vectors";          // folder with manifest.txt (on Windows use an absolute path, e.g. "C:/demo_vectors")
    parameter MAXLEN  = 100000;              // >= largest file size in bytes

    // ---- the original testbench, unchanged ----
    tb_sha256_file_integrity #(.VEC_DIR(VEC_DIR), .MAXLEN(MAXLEN)) u_tb ();

    // ---- what you see in the wave window (read-only copies) ----
    wire [8*64-1:0] test_name  = u_tb.name;          // set radix: ASCII
    wire [31:0]     file_bytes = u_tb.len;           // radix: unsigned decimal
    wire            clk        = u_tb.clk;
    wire            start      = u_tb.start;         // file begins
    wire            last_byte  = u_tb.tlast & u_tb.tvalid & u_tb.tready; // file ends
    wire            busy       = u_tb.busy;
    wire            done       = u_tb.done;          // 1-cycle pulse: result valid
    wire [255:0]    digest     = u_tb.digest;        // computed SHA-256 (hex)
    wire [255:0]    ref_digest = u_tb.ref_digest;    // expected SHA-256 (hex)
    wire            match      = u_tb.match;         // 1 = file unchanged
    wire [2:0]      error      = u_tb.error;         // 000 = no protocol error

    // ---- result held from one 'done' to the next (easy to read when zoomed out)
    reg  [31:0]  result_no     = 0;                  // which file finished
    reg          result_match  = 1'b0;
    reg  [255:0] result_digest = 256'd0;
    reg  [15:0]  match_history = 16'd0;              // one bit per finished file, newest on the right
    reg  [31:0]  files_matched = 0;                  // how many files gave match = 1
    always @(posedge clk) begin
        if (done) begin
            result_no     <= result_no + 1;
            result_match  <= match;
            result_digest <= digest;
            match_history <= {match_history[14:0], match};
            if (match) files_matched <= files_matched + 1;
        end
    end

    // ---- one summary line per file in the Tcl console ----
    always @(posedge clk)
        if (done) $display("VIEW file %0d  %0s  match=%0d  (%0s)", result_no + 1, test_name, match,
                           match ? "unchanged" : "CHANGED / mismatch");
endmodule
