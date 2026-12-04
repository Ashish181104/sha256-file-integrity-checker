// =============================================================================
// sha256_compression_state
// -----------------------------------------------------------------------------
// Working variables a..h (8 x 32 FF) plus the two round-term pipeline registers:
//   k_cur : K[t]               (used by the baseline round)
//   p     : h + K[t] + W[t]    (used by the precompute round)
//
// load  (prefill cycle P2): a..h <= initial state, p <= H7_init + K[0] + W[0]
// round (round t)         : a..h <= round(a..h), p <= g + K[t+1] + W[t+1]
//                           (g in round t becomes h in round t+1)
//
// Intended hardware: 256 + 32 + 32 FDRE (clock-enable only, no reset - the
// values are always loaded before use), one 3-input 32-bit adder for p and a
// 2:1 mux on the p adder's first operand. Unused registers (k_cur when
// PRECOMPUTE=1, p when PRECOMPUTE=0) are removed by synthesis.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_compression_state (
    input  wire         clk,
    input  wire         load,      // initialise from state_init
    input  wire         round,     // execute one round
    input  wire [255:0] state_init,// {a,b,c,d,e,f,g,h} initial values
    input  wire [31:0]  a_new,
    input  wire [31:0]  e_new,
    input  wire [31:0]  k_q,       // ROM output: K[t+1] in round t, K[0] in P2
    input  wire [31:0]  w_next,    // W[t+1] in round t, W[0] in P2
    output reg  [31:0]  a, b, c, d, e, f, g, h,
    output reg  [31:0]  k_cur,
    output reg  [31:0]  p
);
    wire [31:0] p_base = load ? state_init[31:0] : g;   // h of the next round
    wire [31:0] p_next = p_base + k_q + w_next;

    always @(posedge clk) begin
        if (load) begin
            {a, b, c, d, e, f, g, h} <= state_init;
        end else if (round) begin
            {a, b, c, d, e, f, g, h} <= {a_new, a, b, c, e_new, e, f, g};
        end
        if (load || round) begin
            k_cur <= k_q;
            p     <= p_next;
        end
    end
endmodule
`default_nettype wire
