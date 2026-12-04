// =============================================================================
// file_input_controller
// -----------------------------------------------------------------------------
// AXI4-Stream (byte-wide) slave front end. Accepts bytes only inside an armed
// transaction (between 'start_accept' and the beat carrying TLAST) and forwards
// them to the padding engine with backpressure.
//
// Protocol (documented in README):
//   * Byte order = stream order = file order (first byte -> MSB of word 0).
//   * TKEEP=1 : TDATA carries a byte.  TKEEP=0 is legal only with TLAST=1 and
//     terminates the message without a byte (needed for an EMPTY file).
//   * TREADY=0 outside a transaction: early data is back-pressured, not lost.
// Error handling (sticky flags, reported by status_controller):
//   * err_keep : TKEEP=0 && TLAST=0 beat -> consumed and dropped.
//   * err_len  : byte arrives when the length counter is saturated -> byte
//                dropped (TLAST still honoured so the transaction completes).
//
// Intended hardware: a 1-bit 'armed' state FF and a few gates. No datapath FFs.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module file_input_controller (
    input  wire       clk,
    input  wire       rst,
    input  wire       start_accept,   // pulse from status_controller
    // AXI4-Stream slave
    input  wire [7:0] s_axis_tdata,
    input  wire       s_axis_tkeep,
    input  wire       s_axis_tlast,
    input  wire       s_axis_tvalid,
    output wire       s_axis_tready,
    // to padding engine
    output wire       pe_valid,
    output wire       pe_keep,
    output wire       pe_last,
    output wire [7:0] pe_data,
    input  wire       pe_ready,
    input  wire       pe_len_full,
    // error pulses
    output wire       err_keep,
    output wire       err_len,
    output reg        armed
);
    wire legal   = s_axis_tkeep | s_axis_tlast;
    // illegal beats are consumed without bothering the padding engine
    assign s_axis_tready = armed & (pe_ready | ~legal);
    wire   fire          = s_axis_tvalid & s_axis_tready;

    assign pe_valid = armed & s_axis_tvalid & legal;
    assign pe_keep  = s_axis_tkeep & ~pe_len_full;
    assign pe_last  = s_axis_tlast;
    assign pe_data  = s_axis_tdata;

    assign err_keep = fire & ~legal;
    assign err_len  = fire & s_axis_tkeep & pe_len_full;

    always @(posedge clk) begin
        if (rst)                         armed <= 1'b0;
        else if (start_accept)           armed <= 1'b1;
        else if (fire && s_axis_tlast)   armed <= 1'b0;
    end
endmodule
`default_nettype wire
