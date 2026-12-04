// =============================================================================
// sha256_round_function
// -----------------------------------------------------------------------------
// Combinational SHA-256 round (FIPS 180-4 sec. 6.2.2 step 3):
//   T1 = h + Sigma1(e) + Ch(e,f,g) + K[t] + W[t]
//   T2 = Sigma0(a) + Maj(a,b,c)
//   a' = T1 + T2 ,  e' = d + T1   (b..d, f..h are plain shifts in the state reg)
//
// PRECOMPUTE = 0 (baseline): T1 uses h, k_t and w_t directly (5 operands).
// PRECOMPUTE = 1 (optimised): p = h + K[t] + W[t] was computed one cycle earlier
//   by sha256_compression_state, so T1 = p + Sigma1(e) + Ch(e,f,g) (3 operands).
//   The K-ROM output and the schedule register leave the critical path.
//
// Intended hardware: Sigma/Ch/Maj = one LUT level per bit (3-input functions);
// all '+' are 32-bit modulo-2^32 adders mapped onto CARRY4 chains. No muxes.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_round_function #(
    parameter PRECOMPUTE = 1
) (
    /* verilator lint_off UNUSEDSIGNAL */  // h/k_t/w_t or p_t unused, by variant
    input  wire [31:0] a, b, c, d, e, f, g, h,
    input  wire [31:0] k_t,     // K[t]          (baseline only)
    input  wire [31:0] w_t,     // W[t]          (baseline only)
    input  wire [31:0] p_t,     // h + K[t] + W[t] (precompute only)
    /* verilator lint_on UNUSEDSIGNAL */
    output wire [31:0] a_new,
    output wire [31:0] e_new
);
    wire [31:0] bsig0 = {a[1:0],  a[31:2]}  ^ {a[12:0], a[31:13]} ^ {a[21:0], a[31:22]};
    wire [31:0] bsig1 = {e[5:0],  e[31:6]}  ^ {e[10:0], e[31:11]} ^ {e[24:0], e[31:25]};
    wire [31:0] ch    = (e & f) ^ (~e & g);
    wire [31:0] maj   = (a & b) ^ (a & c) ^ (b & c);

    wire [31:0] t1;
    generate
        if (PRECOMPUTE != 0) begin : g_pre
            assign t1 = p_t + bsig1 + ch;
        end else begin : g_base
            assign t1 = h + bsig1 + ch + k_t + w_t;
        end
    endgenerate

    wire [31:0] t2 = bsig0 + maj;

    assign a_new = t1 + t2;
    assign e_new = d  + t1;
endmodule
`default_nettype wire
