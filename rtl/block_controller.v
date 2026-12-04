// =============================================================================
// block_controller
// -----------------------------------------------------------------------------
// Bank-ownership tracker for message_buffer (a block-granular FIFO):
//   writer side : wr_ready = current write bank is empty;
//                 commit (pulse) marks it full, stores the 'last block' flag,
//                 advances the write pointer.
//   reader side : blk_avail = current read bank is full (+ its metadata);
//                 release (pulse) marks it empty, advances the read pointer.
// A bank is owned by exactly one side at any time, so the padding engine can
// fill block n+1 while the core compresses block n (ping-pong).
//
// Intended hardware: NBANKS full flags + NBANKS metadata FFs + two BANK_W-bit
// pointers, one small set/clear decoder per bank. Control state is
// synchronously reset.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module block_controller #(
    parameter NBANKS = 2,
    parameter BANK_W = 1
) (
    input  wire              clk,
    input  wire              rst,
    // writer (padding engine)
    output wire              wr_ready,
    output wire [BANK_W-1:0] wr_bank,
    input  wire              commit,
    input  wire              commit_last,
    // reader (core)
    output wire              blk_avail,
    output wire              blk_avail_next,
    output wire              blk_last,
    output wire [BANK_W-1:0] rd_bank,
    input  wire              release_blk,
    // status
    output wire              empty      // no block pending
);
    reg [NBANKS-1:0] full;
    reg [NBANKS-1:0] meta_last;
    reg [BANK_W-1:0] wptr, rptr;

    wire [BANK_W-1:0] rptr_nx = rptr + 1'b1;
    wire              do_commit  = commit      & ~full[wptr];
    wire              do_release = release_blk &  full[rptr];

    // pointers
    always @(posedge clk) begin
        if (rst) begin
            wptr <= {BANK_W{1'b0}};
            rptr <= {BANK_W{1'b0}};
        end else begin
            if (do_commit)  wptr <= wptr + 1'b1;
            if (do_release) rptr <= rptr_nx;
        end
    end

    // one set/clear decoder per bank (no variable-index writes)
    genvar i;
    generate
        for (i = 0; i < NBANKS; i = i + 1) begin : g_bank
            wire set_i = do_commit  && (wptr == i);
            wire clr_i = do_release && (rptr == i);
            always @(posedge clk) begin
                if (rst)        full[i] <= 1'b0;
                else if (set_i) full[i] <= 1'b1;
                else if (clr_i) full[i] <= 1'b0;
            end
            // metadata only needs to be valid while the bank is full
            always @(posedge clk) if (set_i) meta_last[i] <= commit_last;
        end
    endgenerate

    assign wr_ready       = ~full[wptr];
    assign wr_bank        = wptr;
    assign blk_avail      = full[rptr];
    assign blk_avail_next = full[rptr_nx];
    assign blk_last       = meta_last[rptr];
    assign rd_bank        = rptr;
    assign empty          = ~|full;
endmodule
`default_nettype wire
