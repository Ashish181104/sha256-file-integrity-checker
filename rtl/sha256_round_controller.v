// =============================================================================
// sha256_round_controller
// -----------------------------------------------------------------------------
// Block-level FSM of the iterative core. One block = 68 cycles:
//   P0          : read M[0] from message_buffer (sync read, latency 1)
//   P1          : read M[1], ROM read K[0], schedule writes M[0] (slot 0)
//   P2          : read M[2], ROM read K[1], schedule writes M[1] (slot 1),
//                 a..h <= H ;  p <= H7 + K[0] + W[0]   (H = IV for block 0)
//   RND t=0..63 : read M[t+3] (t<=12), ROM read K[t+2], schedule produces
//                 W[t+2] (message word if t<=13 else expansion), one round
//   UPD         : H <= H + a..h, release the buffer bank, flag last block
// After UPD the FSM goes straight to P0 if the next bank is already full.
//
// Intended hardware: one-hot/binary state register (Vivado chooses encoding),
// a 6-bit round counter, a few 4/6-bit adders for addresses (t+2, t+3, t+11).
// Only control flops are reset (synchronous, active-high).
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_round_controller (
    input  wire       clk,
    input  wire       rst,
    // block handshake with block_controller
    input  wire       blk_avail,       // bank at the read pointer is full
    input  wire       blk_avail_next,  // bank after the read pointer is full
    input  wire       blk_last,        // metadata of the bank at the read pointer
    output wire       blk_release,     // pulse: block consumed
    output wire       msg_final,       // pulse: last block of a message consumed
    // message buffer read port
    output reg        mb_rd_en,
    output reg  [3:0] mb_rd_addr,
    // constants ROM
    output reg        k_en,
    output reg  [5:0] k_addr,
    // message schedule
    output reg        ws_en,
    output reg        ws_ld_msg,
    output reg  [3:0] ws_waddr,
    output wire [3:0] ws_raddr_m5,
    output wire [3:0] ws_raddr_m13,
    // compression state / accumulator
    output wire       st_load,
    output wire       st_round,
    output wire       acc_update,
    output wire       core_busy
);
    localparam [2:0] S_IDLE = 3'd0, S_P0 = 3'd1, S_P1 = 3'd2, S_P2 = 3'd3,
                     S_RND  = 3'd4, S_UPD = 3'd5;

    reg [2:0] state, state_nx;
    reg [5:0] t;
    reg       cur_last;

    // ---------------- state register (reset) ----------------
    always @(posedge clk) begin
        if (rst) state <= S_IDLE;
        else     state <= state_nx;
    end

    always @(*) begin
        state_nx = state;
        case (state)
            S_IDLE : if (blk_avail) state_nx = S_P0;
            S_P0   : state_nx = S_P1;
            S_P1   : state_nx = S_P2;
            S_P2   : state_nx = S_RND;
            S_RND  : if (t == 6'd63) state_nx = S_UPD;
            S_UPD  : state_nx = blk_avail_next ? S_P0 : S_IDLE;
            default: state_nx = S_IDLE;
        endcase
    end

    // ---------------- counters / block metadata ----------------
    always @(posedge clk) begin
        if (rst) begin
            t <= 6'd0;
        end else if (state == S_RND) begin
            t <= t + 6'd1;          // wraps to 0 after round 63
        end else begin
            t <= 6'd0;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            cur_last <= 1'b0;
        end else if (state == S_P0) begin   // read pointer is stable in P0
            cur_last <= blk_last;
        end
    end

    // ---------------- datapath control (decoded from state) ----------------
    wire [5:0] t_p2  = t + 6'd2;
    wire [3:0] t_p3  = t[3:0] + 4'd3;
    assign ws_raddr_m5  = t[3:0] + 4'd11;
    assign ws_raddr_m13 = t[3:0] + 4'd3;

    always @(*) begin
        mb_rd_en   = 1'b0;  mb_rd_addr = 4'd0;
        k_en       = 1'b0;  k_addr     = 6'd0;
        ws_en      = 1'b0;  ws_ld_msg  = 1'b0;  ws_waddr = 4'd0;
        case (state)
            S_P0: begin
                mb_rd_en = 1'b1; mb_rd_addr = 4'd0;
            end
            S_P1: begin
                mb_rd_en = 1'b1; mb_rd_addr = 4'd1;
                k_en     = 1'b1; k_addr     = 6'd0;
                ws_en    = 1'b1; ws_ld_msg  = 1'b1; ws_waddr = 4'd0;
            end
            S_P2: begin
                mb_rd_en = 1'b1; mb_rd_addr = 4'd2;
                k_en     = 1'b1; k_addr     = 6'd1;
                ws_en    = 1'b1; ws_ld_msg  = 1'b1; ws_waddr = 4'd1;
            end
            S_RND: begin
                mb_rd_en   = (t <= 6'd12);
                mb_rd_addr = t_p3;
                k_en       = 1'b1;  k_addr = t_p2;        // K[64],K[65] wrap: unused
                ws_en      = 1'b1;
                ws_ld_msg  = (t <= 6'd13);                 // W[t+2] = M[t+2]
                ws_waddr   = t_p2[3:0];
            end
            default: ;
        endcase
    end

    assign st_load     = (state == S_P2);
    assign st_round    = (state == S_RND);
    assign acc_update  = (state == S_UPD);
    assign blk_release = (state == S_UPD);
    assign msg_final   = (state == S_UPD) & cur_last;
    assign core_busy   = (state != S_IDLE);

endmodule
`default_nettype wire
