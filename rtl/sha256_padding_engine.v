// =============================================================================
// sha256_padding_engine
// -----------------------------------------------------------------------------
// Streaming FIPS 180-4 padding (sec. 5.1.1) + big-endian word packing.
// Input : byte stream (valid/ready), in_keep = byte present, in_last = end.
// Output: 32-bit word writes into the current message_buffer bank and a
//         'commit' pulse after every 64th byte (one 512-bit block).
//
// Byte sequence emitted for an L-byte message:
//   M[0..L-1], 0x80, 0x00 ... until pos == 56 (mod 64), then the 64-bit
//   big-endian bit length 8*L in the last 8 bytes of the final block.
// The padding is produced one byte per cycle, the same rate as data, so the
// whole engine is a single byte-wide path: one 4:1 byte mux -> 24-bit packing
// shift register -> RAM write port. No full-block register file is built.
//
// FSM: IDLE -> DATA -> PAD80 -> (ZERO) -> LEN -> IDLE
// Max message length: 2^LEN_W - 1 bytes (default LEN_W = 32 -> 4 GiB - 1).
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none
module sha256_padding_engine #(
    parameter LEN_W = 32                 // byte-counter width (1..60)
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        msg_start,        // pulse: new message begins
    // byte input
    input  wire        in_valid,
    input  wire        in_keep,
    input  wire        in_last,
    input  wire [7:0]  in_data,
    output wire        in_ready,
    output wire        len_full,         // byte counter saturated
    // block buffer write side
    input  wire        wr_ready,         // current bank free
    output reg         buf_we,
    output reg  [3:0]  buf_word,
    output reg  [31:0] buf_wdata,
    output reg         commit,
    output reg         commit_last,
    output wire        pad_busy
);
    localparam [2:0] P_IDLE = 3'd0, P_DATA = 3'd1, P_PAD80 = 3'd2,
                     P_ZERO = 3'd3, P_LEN  = 3'd4;

    reg [2:0]       st;
    reg [5:0]       pos;        // byte position inside current block
    reg [LEN_W-1:0] len;        // message length in bytes
    reg [23:0]      pack;       // first 3 bytes of the word being assembled

    // 8*L as a 64-bit big-endian length field (LEN_W <= 60, so no overflow)
    wire [63:0] bitlen = {{(61-LEN_W){1'b0}}, len, 3'b000};
    // 'commit' is registered: the block controller sees it one cycle late, so
    // the cycle right after a commit is stalled until wr_ready refers to the
    // next bank.
    wire        wr_ok  = wr_ready & ~commit;
    wire [2:0]  lidx   = pos[2:0];               // 0..7 inside length field

    // ---------------- byte source (one 4:1 byte mux) ----------------
    reg       emit;
    reg [7:0] ebyte;
    always @(*) begin
        emit  = 1'b0;
        ebyte = 8'h00;
        case (st)
            P_DATA : begin emit = in_valid & in_keep & wr_ok; ebyte = in_data; end
            P_PAD80: begin emit = wr_ok;  ebyte = 8'h80; end
            P_ZERO : begin emit = wr_ok;  ebyte = 8'h00; end
            P_LEN  : begin emit = wr_ok;  ebyte = bitlen[63 - 8*lidx -: 8]; end
            default: ;
        endcase
    end

    assign in_ready = (st == P_DATA) & wr_ok;
    assign len_full = &len;
    assign pad_busy = (st != P_IDLE);

    wire       in_fire = in_valid & in_ready;
    wire [5:0] pos_nx  = pos + 6'd1;

    // ---------------- FSM + counters (reset) ----------------
    always @(posedge clk) begin
        if (rst) begin
            st        <= P_IDLE;
            pos       <= 6'd0;
            len       <= {LEN_W{1'b0}};
        end else begin
            if (msg_start) begin
                st        <= P_DATA;
                pos       <= 6'd0;
                len       <= {LEN_W{1'b0}};
            end else begin
                if (emit) pos <= pos_nx;
                case (st)
                    P_DATA: begin
                        if (in_fire && in_keep && !len_full) len <= len + 1'b1;
                        if (in_fire && in_last) st <= P_PAD80;
                    end
                    P_PAD80: if (emit) st <= (pos_nx == 6'd56) ? P_LEN : P_ZERO;
                    P_ZERO : if (emit && pos_nx == 6'd56) st <= P_LEN;
                    P_LEN  : if (emit && pos == 6'd63) st <= P_IDLE;
                    default: ;
                endcase
            end
        end
    end

    // ---------------- word packing + block commit ----------------
    always @(posedge clk) begin
        if (emit) pack <= {pack[15:0], ebyte};
    end

    always @(posedge clk) begin
        if (rst) begin
            buf_we <= 1'b0;
            commit <= 1'b0;
        end else begin
            buf_we <= emit & (pos[1:0] == 2'b11);
            commit <= emit & (pos == 6'd63);
        end
        // data-path side of the registered write (no reset needed)
        buf_word     <= pos[5:2];
        buf_wdata    <= {pack, ebyte};
        commit_last  <= (st == P_LEN);
    end

endmodule
`default_nettype wire
