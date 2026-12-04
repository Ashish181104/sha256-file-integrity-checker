// =============================================================================
// digest_comparator
// -----------------------------------------------------------------------------
// Latches the 256-bit reference digest at transaction start and compares it
// with the computed digest when 'compare' is pulsed:
//     match = ~|(digest ^ ref)        (XOR + OR-reduction, no early exit)
// The comparison is a fixed-depth logic tree evaluated in one fixed clock
// cycle, so the result time never depends on WHERE digests differ. (This
// removes the classic early-exit timing leak of software memcmp; it is not a
// claim of power/EM side-channel resistance.)
//
// Intended hardware: 256 FDRE for ref, 256 XOR folded into LUT6 with the
// reduction (~43 LUT6 for the first level, then a small OR tree), 1 FF result.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module digest_comparator (
    input  wire         clk,
    input  wire         rst,
    input  wire         ref_load,     // pulse: capture reference digest
    input  wire [255:0] ref_digest,
    input  wire         compare,      // pulse: evaluate
    input  wire [255:0] digest,
    output reg          match
);
    reg [255:0] ref_q;
    always @(posedge clk) if (ref_load) ref_q <= ref_digest;

    wire diff = |(digest ^ ref_q);

    always @(posedge clk) begin
        if (rst || ref_load) match <= 1'b0;
        else if (compare)    match <= ~diff;
    end
endmodule
`default_nettype wire
