// =============================================================================
// sha256_checker_monitors  (simulation only, plain Verilog-2005)
// -----------------------------------------------------------------------------
// Assertion monitors for sha256_file_integrity_top written as ordinary
// clocked Verilog checks (no SystemVerilog). Instantiate inside a testbench
// that names the DUT instance 'dut'; internal signals are reached through
// Verilog upward hierarchical references (dut.u_xxx.signal).
//
// Every check runs on every clock edge while not in reset. A failure prints
// "ASSERTION FAILED <id>" and increments 'fails', which the testbench adds to
// its error count.
//
//  A01 done is a single-cycle pulse            A08 buffer write only to owned bank
//  A02 done only while busy                    A09 core reads/releases owned bank
//  A03 busy drops right after done             A10 msg_final only inside a txn
//  A04 busy rises only after start             A11 bank flags form a FIFO window
//  A05 no premature done (final 2 cycles ago)  A12 padding: length in bytes 56..63
//  A06 digest/match stable while idle          A13 core: P0..UPD = 68 cycles, t=0 outside rounds
//  A07 TREADY only inside a transaction        A14 a bank is never taken away from the core
//                                              A15 match stays 0 until the result (no stale match)
// =============================================================================
`timescale 1ns/1ps
module sha256_checker_monitors #(
    parameter NBANKS = 2,
    parameter BANK_W = 1
) (
    input wire clk,
    input wire rst
);
    // encodings used by the RTL FSMs
    localparam P_IDLE = 3'd0, P_ZERO = 3'd3, P_LEN = 3'd4;   // sha256_padding_engine
    localparam S_P0 = 3'd1, S_RND = 3'd4, S_UPD = 3'd5;      // sha256_round_controller

    integer fails = 0;
    integer checks = 0;

    // previous-cycle samples
    reg         rst_q = 1'b1, done_q = 1'b0, busy_q = 1'b0, start_q = 1'b0;
    reg         final_q = 1'b0, final_q2 = 1'b0, match_q = 1'b0;
    reg [255:0] digest_q = 256'd0;
    reg [6:0]   cyc_since_p0 = 7'd0;
    reg         in_block = 1'b0;

    task fail;
        input [8*4-1:0] id;
        input [8*48-1:0] msg;
        begin
            fails = fails + 1;
            if (fails <= 25) $display("ASSERTION FAILED %0s: %0s at %0t", id, msg, $time);
        end
    endtask

    integer i;
    reg [BANK_W-1:0] used, off;

    always @(posedge clk) begin
        if (!rst && !rst_q) begin
            checks = checks + 1;
            // ---------------- transaction / status ----------------
            if (dut.done && done_q)                         fail("A01", "done wider than one cycle");
            if (dut.done && !dut.busy)                      fail("A02", "done while not busy");
            if (done_q && dut.busy)                         fail("A03", "busy still high after done");
            if (dut.busy && !busy_q && !start_q)            fail("A04", "busy rose without start");
            if (dut.done && !done_q && !final_q2)           fail("A05", "done without final block");
            if (!busy_q && !start_q &&
                (dut.digest !== digest_q || dut.match !== match_q))
                                                            fail("A06", "digest/match changed while idle");
            // ---------------- interfaces / ownership ----------------
            if (dut.s_axis_tready && !dut.busy)             fail("A07", "TREADY outside a transaction");
            if ((dut.buf_we || dut.commit) && !dut.wr_ready) fail("A08", "write into a full bank");
            if ((dut.mb_rd_en || dut.blk_release) && !dut.blk_avail)
                                                            fail("A09", "core used a bank it does not own");
            if (dut.msg_final && !dut.busy)                 fail("A10", "msg_final outside a transaction");
            // ---------------- block controller FIFO shape ----------------
            used = dut.u_blkctl.wptr - dut.u_blkctl.rptr;
            for (i = 0; i < NBANKS; i = i + 1) begin
                off = i - dut.u_blkctl.rptr;
                if (dut.u_blkctl.wptr != dut.u_blkctl.rptr &&
                    dut.u_blkctl.full[i] != (off < used))   fail("A11", "bank flags not a FIFO window");
            end
            if (dut.u_blkctl.wptr == dut.u_blkctl.rptr &&
                !(dut.u_blkctl.full == {NBANKS{1'b0}} || dut.u_blkctl.full == {NBANKS{1'b1}}))
                                                            fail("A11", "bank flags inconsistent");
            // ---------------- padding engine ----------------
            if (dut.u_pad.st == P_LEN  && dut.u_pad.pos[5:3] != 3'b111) fail("A12", "length outside bytes 56..63");
            if (dut.u_pad.st == P_ZERO && dut.u_pad.pos == 6'd56)       fail("A12", "zero fill past byte 55");
            if (dut.u_pad.emit && (!dut.wr_ready || dut.commit))         fail("A12", "padding byte into busy bank");
            if (dut.u_pad.st > P_LEN)                                    fail("A12", "illegal padding state");
            // ---------------- core block timing ----------------
            if (dut.u_core.u_ctrl.state != S_RND && dut.u_core.u_ctrl.t != 6'd0)
                                                            fail("A13", "round counter not idle");
            if (dut.u_core.u_ctrl.state == S_UPD && cyc_since_p0 != 7'd67)
                                                            fail("A13", "block did not take 68 cycles");
            if (in_block && !dut.blk_avail)                 fail("A14", "bank taken away from the core");
            if (dut.busy && !dut.done && dut.match)         fail("A15", "stale match before result");
        end
        // samples for the next edge
        rst_q    <= rst;
        done_q   <= dut.done;
        busy_q   <= dut.busy;
        start_q  <= dut.start;
        final_q  <= dut.msg_final;
        final_q2 <= final_q;
        digest_q <= dut.digest;
        match_q  <= dut.match;
        cyc_since_p0 <= (dut.u_core.u_ctrl.state == S_P0) ? 7'd1 : cyc_since_p0 + 7'd1;
        in_block <= (dut.u_core.u_ctrl.state != 3'd0) && !(dut.u_core.u_ctrl.state == S_UPD);
    end
endmodule
