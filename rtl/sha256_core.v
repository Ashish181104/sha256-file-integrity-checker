// =============================================================================
// sha256_core
// -----------------------------------------------------------------------------
// Iterative SHA-256 compression engine, one round per clock, 68 cycles/block.
// Reads 512-bit blocks word-by-word from message_buffer (sync read port) and
// keeps the chaining value H across blocks of the same message.
//
//   sha256_round_controller   FSM, counters, addresses
//   sha256_message_schedule   16 x 32 ring in distributed RAM (RAM32M)
//   sha256_constants_rom      64 x 32 sync ROM (LUT or BRAM)
//   sha256_round_function     Sigma/Ch/Maj + modular adders (LUT + CARRY4)
//   sha256_compression_state  a..h, p, k_cur registers
//   sha256_final_accumulator  H0..H7 registers + feed-forward adders
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_core #(
    parameter PRECOMPUTE = 1,
    parameter ROM_STYLE  = "distributed"
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         msg_init,     // pulse at transaction start: H <= IV
    input  wire         blk_avail,
    input  wire         blk_avail_next,
    input  wire         blk_last,
    output wire         blk_release,
    output wire         msg_final,
    output wire         mb_rd_en,
    output wire [3:0]   mb_rd_addr,
    input  wire [31:0]  mb_rd_data,
    output wire [255:0] digest,
    output wire         core_busy
);
    wire       k_en;   wire [5:0] k_addr;  wire [31:0] k_q;
    wire       ws_en, ws_ld_msg;
    wire [3:0] ws_waddr, ws_raddr_m5, ws_raddr_m13;
    wire [31:0] w0, w1;
    wire       st_load, st_round, acc_update;
    wire [31:0] a, b, c, d, e, f, g, h, k_cur, p;
    wire [31:0] a_new, e_new;

    sha256_round_controller u_ctrl (
        .clk(clk), .rst(rst),
        .blk_avail(blk_avail), .blk_avail_next(blk_avail_next),
        .blk_last(blk_last),
        .blk_release(blk_release), .msg_final(msg_final),
        .mb_rd_en(mb_rd_en), .mb_rd_addr(mb_rd_addr),
        .k_en(k_en), .k_addr(k_addr),
        .ws_en(ws_en), .ws_ld_msg(ws_ld_msg), .ws_waddr(ws_waddr),
        .ws_raddr_m5(ws_raddr_m5), .ws_raddr_m13(ws_raddr_m13),
        .st_load(st_load), .st_round(st_round),
        .acc_update(acc_update),
        .core_busy(core_busy)
    );

    sha256_constants_rom #(.ROM_STYLE(ROM_STYLE)) u_rom (
        .clk(clk), .en(k_en), .addr(k_addr), .k_q(k_q)
    );

    sha256_message_schedule u_sched (
        .clk(clk), .en(ws_en), .ld_msg(ws_ld_msg), .msg_word(mb_rd_data),
        .waddr(ws_waddr), .raddr_m5(ws_raddr_m5), .raddr_m13(ws_raddr_m13),
        .w0(w0), .w1(w1)
    );

    sha256_round_function #(.PRECOMPUTE(PRECOMPUTE)) u_round (
        .a(a), .b(b), .c(c), .d(d), .e(e), .f(f), .g(g), .h(h),
        .k_t(k_cur), .w_t(w0), .p_t(p),
        .a_new(a_new), .e_new(e_new)
    );

    sha256_compression_state u_state (
        .clk(clk), .load(st_load), .round(st_round),
        .state_init(digest), .a_new(a_new), .e_new(e_new),
        .k_q(k_q), .w_next(w1),
        .a(a), .b(b), .c(c), .d(d), .e(e), .f(f), .g(g), .h(h),
        .k_cur(k_cur), .p(p)
    );

    sha256_final_accumulator u_acc (
        .clk(clk), .init(msg_init), .update(acc_update),
        .work({a, b, c, d, e, f, g, h}),
        .digest(digest)
    );
endmodule
`default_nettype wire
