// =============================================================================
// sha256_file_integrity_top
// -----------------------------------------------------------------------------
// SHA-256 File-Integrity Checker (FIPS 180-4).
//
//  AXIS bytes -> file_input_controller -> sha256_padding_engine
//             -> message_buffer (ping-pong RAM) <- block_controller
//             -> sha256_core (iterative, 68 cycles / 512-bit block)
//             -> digest_comparator -> done / match
//
// Transaction:
//   1. Pulse 'start' (1 cycle) with 'ref_digest' valid while busy == 0.
//   2. Stream the file bytes on s_axis_* (TLAST on the final byte; an empty
//      file is a single beat with TKEEP=0, TLAST=1).
//   3. 'done' pulses for exactly one cycle; 'digest' and 'match' are valid in
//      that cycle and stay stable until the next 'start'.
//
// Clock/reset: single clock 'clk'; 'rst' synchronous, active-high, resets
// control state only (datapath RAMs/registers are not reset by design).
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_file_integrity_top #(
    parameter PRECOMPUTE    = 1,              // 0 = baseline round, 1 = h+K+W precompute
    parameter NBANKS        = 2,              // message_buffer banks (power of 2, >= 2)
    parameter BANK_W        = 1,              // log2(NBANKS)
    parameter BUF_RAM_STYLE = "distributed",  // "distributed" | "block"
    parameter ROM_STYLE     = "distributed",  // "distributed" | "block"
    parameter LEN_W         = 32              // max file = 2^LEN_W - 1 bytes
) (
    input  wire         clk,
    input  wire         rst,
    // control
    input  wire         start,
    input  wire [255:0] ref_digest,
    // AXI4-Stream byte input
    input  wire [7:0]   s_axis_tdata,
    input  wire         s_axis_tkeep,
    input  wire         s_axis_tlast,
    input  wire         s_axis_tvalid,
    output wire         s_axis_tready,
    // results
    output wire [255:0] digest,
    output wire         done,
    output wire         match,
    output wire         busy,
    output wire [2:0]   error
);
    // ---------------- status / transaction ----------------
    wire start_accept, compare, msg_final, err_keep, err_len;

    status_controller u_status (
        .clk(clk), .rst(rst), .start(start), .msg_final(msg_final),
        .err_keep(err_keep), .err_len(err_len),
        .start_accept(start_accept), .compare(compare),
        .busy(busy), .done(done), .error(error)
    );

    // ---------------- input + padding ----------------
    wire       pe_valid, pe_keep, pe_last, pe_ready, pe_len_full;
    wire [7:0] pe_data;
    /* verilator lint_off UNUSEDSIGNAL */  // observability-only (assertions, debug)
    wire       fic_armed;
    /* verilator lint_on UNUSEDSIGNAL */

    file_input_controller u_fic (
        .clk(clk), .rst(rst), .start_accept(start_accept),
        .s_axis_tdata(s_axis_tdata), .s_axis_tkeep(s_axis_tkeep),
        .s_axis_tlast(s_axis_tlast), .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .pe_valid(pe_valid), .pe_keep(pe_keep), .pe_last(pe_last),
        .pe_data(pe_data), .pe_ready(pe_ready), .pe_len_full(pe_len_full),
        .err_keep(err_keep), .err_len(err_len), .armed(fic_armed)
    );

    wire              wr_ready, buf_we, commit, commit_last;
    /* verilator lint_off UNUSEDSIGNAL */
    wire              pad_busy;
    /* verilator lint_on UNUSEDSIGNAL */
    wire [3:0]        buf_word;
    wire [31:0]       buf_wdata;
    wire [BANK_W-1:0] wr_bank, rd_bank;

    sha256_padding_engine #(.LEN_W(LEN_W)) u_pad (
        .clk(clk), .rst(rst), .msg_start(start_accept),
        .in_valid(pe_valid), .in_keep(pe_keep), .in_last(pe_last),
        .in_data(pe_data), .in_ready(pe_ready), .len_full(pe_len_full),
        .wr_ready(wr_ready), .buf_we(buf_we), .buf_word(buf_word),
        .buf_wdata(buf_wdata), .commit(commit), .commit_last(commit_last),
        .pad_busy(pad_busy)
    );

    // ---------------- block buffer ----------------
    wire blk_avail, blk_avail_next, blk_last, blk_release;
    /* verilator lint_off UNUSEDSIGNAL */
    wire buf_empty;
    /* verilator lint_on UNUSEDSIGNAL */
    wire mb_rd_en;  wire [3:0] mb_rd_addr;  wire [31:0] mb_rd_data;

    block_controller #(.NBANKS(NBANKS), .BANK_W(BANK_W)) u_blkctl (
        .clk(clk), .rst(rst),
        .wr_ready(wr_ready), .wr_bank(wr_bank), .commit(commit),
        .commit_last(commit_last),
        .blk_avail(blk_avail), .blk_avail_next(blk_avail_next),
        .blk_last(blk_last), .rd_bank(rd_bank),
        .release_blk(blk_release), .empty(buf_empty)
    );

    message_buffer #(.NBANKS(NBANKS), .BANK_W(BANK_W), .RAM_STYLE(BUF_RAM_STYLE)) u_mbuf (
        .clk(clk),
        .we(buf_we), .waddr({wr_bank, buf_word}), .wdata(buf_wdata),
        .re(mb_rd_en), .raddr({rd_bank, mb_rd_addr}), .rdata(mb_rd_data)
    );

    // ---------------- SHA-256 core ----------------
    /* verilator lint_off UNUSEDSIGNAL */
    wire core_busy;
    /* verilator lint_on UNUSEDSIGNAL */
    sha256_core #(.PRECOMPUTE(PRECOMPUTE), .ROM_STYLE(ROM_STYLE)) u_core (
        .clk(clk), .rst(rst), .msg_init(start_accept),
        .blk_avail(blk_avail), .blk_avail_next(blk_avail_next),
        .blk_last(blk_last),
        .blk_release(blk_release), .msg_final(msg_final),
        .mb_rd_en(mb_rd_en), .mb_rd_addr(mb_rd_addr), .mb_rd_data(mb_rd_data),
        .digest(digest), .core_busy(core_busy)
    );

    // ---------------- comparison ----------------
    digest_comparator u_cmp (
        .clk(clk), .rst(rst), .ref_load(start_accept), .ref_digest(ref_digest),
        .compare(compare), .digest(digest), .match(match)
    );

endmodule
`default_nettype wire
