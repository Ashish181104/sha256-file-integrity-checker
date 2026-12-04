// =============================================================================
// sha256_message_schedule
// -----------------------------------------------------------------------------
// 16-word circular message schedule (FIPS 180-4 sec. 6.2.2 step 1), running two
// rounds ahead of the compression function.
//
// While round t executes, this block produces W[t+2] and writes it into ring
// slot (t+2) mod 16. Registers w0/w1 hold W[t] and W[t+1] for the round logic.
//
//   W[t+2] = sigma1(W[t]) + W[t-5] + sigma0(W[t-13]) + W[t-14]
//            sigma1 input = w0 (register)
//            W[t-5]  = ring[(t+11) mod 16]   -> read port A
//            W[t-13] = ring[(t+3)  mod 16]   -> read port B
//            W[t-14] = ring[(t+2)  mod 16]   -> read port D = write address
//
// Intended hardware (Artix-7): the ring is a 16 x 32 distributed RAM with one
// synchronous write port and three asynchronous read ports, one of which shares
// the write address. This is exactly the RAM32M primitive (3 read-only ports +
// 1 read/write port, 32 deep): 16 x RAM32M (2 bits per primitive) = 64 SLICEM
// LUTs, instead of 512 FFs + three 16:1 x 32-bit mux trees.
// The ring must NOT be reset; a reset would force it into flip-flops.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_message_schedule (
    input  wire        clk,
    input  wire        en,        // advance one word (prefill or round cycle)
    input  wire        ld_msg,    // 1: new word is message word M[i]; 0: expand
    input  wire [31:0] msg_word,  // registered read data from message_buffer
    input  wire [3:0]  waddr,     // slot written this cycle = (t+2) mod 16
    input  wire [3:0]  raddr_m5,  // (t+11) mod 16  -> W[t-5]
    input  wire [3:0]  raddr_m13, // (t+3)  mod 16  -> W[t-13]
    output reg  [31:0] w0,        // W[t]
    output reg  [31:0] w1         // W[t+1]
);
    // small sigma functions: rotations/shifts are pure wiring, XOR3 = 1 LUT/bit
    function [31:0] ssig0;
        input [31:0] x;
        ssig0 = {x[6:0],  x[31:7]}  ^ {x[17:0], x[31:18]} ^ {3'b000,  x[31:3]};
    endfunction
    function [31:0] ssig1;
        input [31:0] x;
        ssig1 = {x[16:0], x[31:17]} ^ {x[18:0], x[31:19]} ^ {10'd0, x[31:10]};
    endfunction

    (* ram_style = "distributed" *)
    reg [31:0] ring [0:15];

    wire [31:0] w_m5  = ring[raddr_m5];   // async LUTRAM read
    wire [31:0] w_m13 = ring[raddr_m13];  // async LUTRAM read
    wire [31:0] w_m14 = ring[waddr];      // async read on the write port

    wire [31:0] w_exp = ssig1(w0) + w_m5 + ssig0(w_m13) + w_m14; // mod 2^32
    wire [31:0] w_new = ld_msg ? msg_word : w_exp;

    always @(posedge clk) begin
        if (en) begin
            ring[waddr] <= w_new;   // read-before-write on the same slot
            w0          <= w1;
            w1          <= w_new;
        end
    end
endmodule
`default_nettype wire
