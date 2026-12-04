// =============================================================================
// sha256_constants_rom
// -----------------------------------------------------------------------------
// The 64 SHA-256 round constants K[0..63] (FIPS 180-4, sec. 4.2.2).
//
// Intended hardware: a synchronous-read ROM.
//   * ROM_STYLE = "distributed" (default): 64 x 32 ROM with a 6-bit address is
//     exactly one LUT6 per output bit (32 LUT6) followed by 32 output FFs.
//   * ROM_STYLE = "block": the same ROM in one RAMB18E1 (read latency 1).
// The output is registered in both styles, so the core timing is identical and
// the choice can be made purely on synthesis results.
// No reset on the data path (BRAM output registers / LUT ROMs need none).
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_constants_rom #(
    parameter ROM_STYLE = "distributed"   // "distributed" | "block"
) (
    input  wire        clk,
    input  wire        en,      // read enable
    input  wire [5:0]  addr,    // round index
    output wire [31:0] k_q      // K[addr] one cycle after en
);
    function [31:0] k_const;
        input [5:0] i;
        begin
            case (i)
            6'd0 : k_const = 32'h428a2f98; 6'd1 : k_const = 32'h71374491;
            6'd2 : k_const = 32'hb5c0fbcf; 6'd3 : k_const = 32'he9b5dba5;
            6'd4 : k_const = 32'h3956c25b; 6'd5 : k_const = 32'h59f111f1;
            6'd6 : k_const = 32'h923f82a4; 6'd7 : k_const = 32'hab1c5ed5;
            6'd8 : k_const = 32'hd807aa98; 6'd9 : k_const = 32'h12835b01;
            6'd10: k_const = 32'h243185be; 6'd11: k_const = 32'h550c7dc3;
            6'd12: k_const = 32'h72be5d74; 6'd13: k_const = 32'h80deb1fe;
            6'd14: k_const = 32'h9bdc06a7; 6'd15: k_const = 32'hc19bf174;
            6'd16: k_const = 32'he49b69c1; 6'd17: k_const = 32'hefbe4786;
            6'd18: k_const = 32'h0fc19dc6; 6'd19: k_const = 32'h240ca1cc;
            6'd20: k_const = 32'h2de92c6f; 6'd21: k_const = 32'h4a7484aa;
            6'd22: k_const = 32'h5cb0a9dc; 6'd23: k_const = 32'h76f988da;
            6'd24: k_const = 32'h983e5152; 6'd25: k_const = 32'ha831c66d;
            6'd26: k_const = 32'hb00327c8; 6'd27: k_const = 32'hbf597fc7;
            6'd28: k_const = 32'hc6e00bf3; 6'd29: k_const = 32'hd5a79147;
            6'd30: k_const = 32'h06ca6351; 6'd31: k_const = 32'h14292967;
            6'd32: k_const = 32'h27b70a85; 6'd33: k_const = 32'h2e1b2138;
            6'd34: k_const = 32'h4d2c6dfc; 6'd35: k_const = 32'h53380d13;
            6'd36: k_const = 32'h650a7354; 6'd37: k_const = 32'h766a0abb;
            6'd38: k_const = 32'h81c2c92e; 6'd39: k_const = 32'h92722c85;
            6'd40: k_const = 32'ha2bfe8a1; 6'd41: k_const = 32'ha81a664b;
            6'd42: k_const = 32'hc24b8b70; 6'd43: k_const = 32'hc76c51a3;
            6'd44: k_const = 32'hd192e819; 6'd45: k_const = 32'hd6990624;
            6'd46: k_const = 32'hf40e3585; 6'd47: k_const = 32'h106aa070;
            6'd48: k_const = 32'h19a4c116; 6'd49: k_const = 32'h1e376c08;
            6'd50: k_const = 32'h2748774c; 6'd51: k_const = 32'h34b0bcb5;
            6'd52: k_const = 32'h391c0cb3; 6'd53: k_const = 32'h4ed8aa4a;
            6'd54: k_const = 32'h5b9cca4f; 6'd55: k_const = 32'h682e6ff3;
            6'd56: k_const = 32'h748f82ee; 6'd57: k_const = 32'h78a5636f;
            6'd58: k_const = 32'h84c87814; 6'd59: k_const = 32'h8cc70208;
            6'd60: k_const = 32'h90befffa; 6'd61: k_const = 32'ha4506ceb;
            6'd62: k_const = 32'hbef9a3f7; default: k_const = 32'hc67178f2;
            endcase
        end
    endfunction

    integer i;
    generate
        if (ROM_STYLE == "block") begin : g_bram
            (* rom_style = "block" *)
            reg [31:0] rom [0:63];
            reg [31:0] q;
            initial for (i = 0; i < 64; i = i + 1) rom[i] = k_const(i[5:0]);
            always @(posedge clk) if (en) q <= rom[addr];
            assign k_q = q;
        end else begin : g_lut
            (* rom_style = "distributed" *)
            reg [31:0] rom [0:63];
            reg [31:0] q;
            initial for (i = 0; i < 64; i = i + 1) rom[i] = k_const(i[5:0]);
            always @(posedge clk) if (en) q <= rom[addr];
            assign k_q = q;
        end
    endgenerate
endmodule
`default_nettype wire
