// =============================================================================
// status_controller
// -----------------------------------------------------------------------------
// Transaction FSM of the integrity checker:
//   IDLE --start--> BUSY --core msg_final--> CMP --> DONE --> IDLE
//   * start is accepted only in IDLE (start while busy -> err_start, ignored)
//   * CMP  : digest_comparator evaluates (H was updated in the previous cycle)
//   * DONE : 'done' is a Moore output of this state -> exactly one cycle wide
//   * busy = state != IDLE
// error[2:0] = {err_start_busy, err_len_overflow, err_illegal_keep}, sticky,
// cleared when the next transaction starts.
//
// Intended hardware: 2-bit state register, 3 sticky error FFs, a few gates.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module status_controller (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,
    input  wire       msg_final,      // from core: last block accumulated
    input  wire       err_keep,
    input  wire       err_len,
    output wire       start_accept,
    output wire       compare,
    output wire       busy,
    output wire       done,
    output reg  [2:0] error
);
    localparam [1:0] T_IDLE = 2'd0, T_BUSY = 2'd1, T_CMP = 2'd2, T_DONE = 2'd3;
    reg [1:0] st;

    assign start_accept = start & (st == T_IDLE);
    assign compare      = (st == T_CMP);
    assign done         = (st == T_DONE);
    assign busy         = (st != T_IDLE);

    always @(posedge clk) begin
        if (rst) st <= T_IDLE;
        else case (st)
            T_IDLE : if (start)     st <= T_BUSY;
            T_BUSY : if (msg_final) st <= T_CMP;
            T_CMP  :                st <= T_DONE;
            default:                st <= T_IDLE;   // T_DONE
        endcase
    end

    always @(posedge clk) begin
        if (rst || start_accept) error <= 3'b000;
        else begin
            if (start && st != T_IDLE) error[2] <= 1'b1;
            if (err_len)               error[1] <= 1'b1;
            if (err_keep)              error[0] <= 1'b1;
        end
    end

endmodule
`default_nettype wire
