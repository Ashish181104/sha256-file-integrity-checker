// =============================================================================
// sha256_final_accumulator
// -----------------------------------------------------------------------------
// Chaining value H0..H7 (FIPS 180-4 sec. 6.2.2 step 4):
//   message start (init)  : H <= IV                (Merkle-Damgard start)
//   end of every block    : H_i <= H_i + {a..h}_i  (Davies-Meyer feed-forward)
// The next block always starts from H, so a..h load straight from H: there is
// no 'first ? IV : H' multiplexer (that mux alone cost 256 LUTs).
//
// Intended hardware: 256 flip-flops whose IV load uses the FFs' own
// synchronous set/reset pins (FDSE for '1' bits, FDRE for '0' bits) - zero LUTs
// - plus 8 x 32-bit CARRY4 adders for the feed-forward. H holds the digest and
// is stable between transactions, so no separate digest register is needed.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_final_accumulator (
    input  wire         clk,
    input  wire         init,        // load IV (transaction start)
    input  wire         update,      // add working variables (end of block)
    input  wire [255:0] work,        // {a,b,c,d,e,f,g,h}
    output wire [255:0] digest       // {H0,...,H7} = initial a..h of next block
);
    localparam [255:0] IV = {32'h6a09e667, 32'hbb67ae85, 32'h3c6ef372, 32'ha54ff53a,
                             32'h510e527f, 32'h9b05688c, 32'h1f83d9ab, 32'h5be0cd19};
    genvar i;
    generate
        for (i = 0; i < 8; i = i + 1) begin : g_h
            reg [31:0] hw;   // H[i]: plain register, not a memory
            always @(posedge clk) begin
                if (init)
                    hw <= IV[255-32*i -: 32];
                else if (update)
                    hw <= hw + work[255-32*i -: 32];
            end
            assign digest[255-32*i -: 32] = hw;
        end
    endgenerate

endmodule
`default_nettype wire
