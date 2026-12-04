// =============================================================================
// message_buffer
// -----------------------------------------------------------------------------
// Multi-bank (ping-pong when NBANKS=2) block buffer between the padding engine
// (writer) and the SHA-256 core (reader). Each bank holds one 512-bit block as
// 16 x 32-bit big-endian words.
//
// Simple-dual-port RAM: 1 synchronous write port + 1 synchronous read port
// with a registered output (read latency = 1 cycle). This template is the
// standard Vivado/Yosys inference template for both memory types:
//   RAM_STYLE = "distributed" (default) : NBANKS*16 x 32 LUTRAM (RAM32M/RAM64M)
//                                         + 32 output FFs. For NBANKS=2 this is
//                                         6 x RAM32M (32 deep x 6 bits each).
//   RAM_STYLE = "block"                 : one RAMB18E1 in SDP mode, output
//                                         latch used as the read register.
// No reset on the array or the read register (required for RAM inference).
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module message_buffer #(
    parameter NBANKS    = 2,
    parameter BANK_W    = 1,               // log2(NBANKS)
    parameter RAM_STYLE = "distributed"    // "distributed" | "block"
) (
    input  wire                 clk,
    // write port (padding engine)
    input  wire                 we,
    input  wire [BANK_W+3:0]    waddr,     // {bank, word}
    input  wire [31:0]          wdata,
    // read port (core)
    input  wire                 re,
    input  wire [BANK_W+3:0]    raddr,     // {bank, word}
    output wire [31:0]          rdata      // valid 1 cycle after re
);
    localparam DEPTH = NBANKS * 16;

    generate
        if (RAM_STYLE == "block") begin : g_bram
            (* ram_style = "block" *)
            reg [31:0] mem [0:DEPTH-1];
            reg [31:0] q;
            always @(posedge clk) begin
                if (we) mem[waddr] <= wdata;
                if (re) q <= mem[raddr];
            end
            assign rdata = q;
        end else begin : g_lutram
            (* ram_style = "distributed" *)
            reg [31:0] mem [0:DEPTH-1];
            reg [31:0] q;
            always @(posedge clk) begin
                if (we) mem[waddr] <= wdata;
                if (re) q <= mem[raddr];
            end
            assign rdata = q;
        end
    endgenerate
endmodule
`default_nettype wire
