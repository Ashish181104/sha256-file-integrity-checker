# Final Audit Checklist (Phase 9)

✅ = checked with evidence in this repository · ⏳ = must be done by you in Vivado

| # | Item | Status | Evidence |
|---|---|---|---|
| 1 | Every RTL file compiles as Verilog-2005 | ✅ | `iverilog -g2005`, `verilator --default-language 1364-2005` |
| 2 | No SystemVerilog anywhere (RTL, TB) | ✅ | `scripts/audit.py` keyword scan + no `.sv` files |
| 3 | Module connections complete, no unused/undriven nets | ✅ | `verilator -Wall` clean (PINMISSING/UNDRIVEN/UNUSED); intentional observability nets marked `lint_off` |
| 4 | Signal widths explicit, no accidental extension | ✅ | `verilator -Wall` WIDTH checks; every adder is 32-bit (8 CARRY4) in Yosys stats |
| 5 | Reset behaviour: synchronous, control-only | ✅ | RTL review; cocotb reset tests (idle / streaming / compressing) |
| 6 | Blocking vs non-blocking | ✅ | `verilator -Wall` BLKSEQ (planted bug detected by `audit.py`) |
| 7 | No inferred latches, loops or multiple drivers | ✅ | Yosys `select -assert-none t:$dlatch...; check -assert` |
| 8 | Memory inference (ring, buffer, ROM) | ✅ Yosys / ⏳ Vivado | `synth/yosys/reports/*.inference.txt`; Vivado: `ram_utilization.rpt` |
| 9 | Arithmetic modulo 2^32 | ✅ | 32-bit wires/regs only; NIST vectors pass |
| 10 | 64 K constants + 8 IV words correct | ✅ | `audit.py` recomputes cube/square roots of primes and compares with RTL |
| 11 | Padding correct for all boundary lengths | ✅ | padding unit TB, 30 cocotb lengths, A12 monitor |
| 12 | Multi-block chaining | ✅ | 2-block NIST vectors, 64 KiB file (1025 blocks) |
| 13 | done = 1 cycle, no premature done, busy correct | ✅ | monitors A01–A05, cocotb monitor |
| 14 | Match / mismatch / back-to-back | ✅ | tamper vectors (byte 0/100/255), back-to-back in all TBs |
| 15 | Handshake safety (TREADY, bank ownership) | ✅ | monitors A07–A09, A11, A14 |
| 16 | Protocol errors and length limit | ✅ | cocotb `test_protocol_errors`, `test_length_limit` |
| 17 | Testbench can detect bugs | ✅ | `scripts/mutation_test.py`: 12/12 killed |
| 18 | Expected values independent of the DUT | ✅ | hashlib only; `verify_digest.py` re-check |
| 19 | Simulation-only code separated from RTL | ✅ | `rtl/` has no system tasks/delays (`audit.py`); TB/monitors in `tb/` |
| 20 | Reproducibility | ✅ | `make audit sim yosys mutation`; vectors regenerated from a fixed seed |
| 21 | Vivado utilisation, Fmax, critical path | ⏳ | `scripts/run_synth.tcl`, `scripts/run_impl.tcl`, table in `synthesis_report.md` |
| 22 | Vivado xsim regression | ⏳ | `scripts/run_sim.tcl` |
| 23 | Research references verified | ✅ | `docs/research_review.md` (unverified details marked) |
