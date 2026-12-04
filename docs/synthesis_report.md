# Synthesis and Timing Report

> **Read this first.** Vivado is not available in the environment where this
> project was built, so **no Vivado numbers appear in this report**. All
> resource numbers below are from **Yosys 0.33 `synth_xilinx -family xc7`**.
> It uses the same Artix-7 primitives (LUT6, CARRY4, RAM32M, RAMB18E1, FDRE),
> but its mapping differs from Vivado's, so treat the counts as an
> independent estimate. **Fmax was not measured.** The Vivado scripts in
> `scripts/` produce the real utilisation, RAM-inference and timing reports
> for `xc7a35tcpg236-1`; section 5 says how to run them and what to fill in.

## 1. Inference evidence (Yosys memory mapper log)

`synth/yosys/reports/*.inference.txt`:

```
mapping memory ...sha256_message_schedule.ring        via $__XILINX_LUTRAM_QP_     (quad-port LUTRAM = RAM32M)
mapping memory ...message_buffer.g_lutram.mem          via $__XILINX_LUTRAM_SDP_    (BUF_RAM_STYLE="distributed")
mapping memory ...message_buffer.g_bram.mem            via $__XILINX_BLOCKRAM_SDP_  (BUF_RAM_STYLE="block")
mapping memory ...sha256_constants_rom.g_bram.rom      via $__XILINX_BLOCKRAM_SDP_  (ROM_STYLE="block")
```

`ROM_STYLE="distributed"` gives a 32-LUT6 ROM: one 6-input LUT per output bit
plus 32 output FFs (see the module table). Vivado's `rom_style="distributed"`
targets the same structure. Yosys 0.33 has no LUT-ROM entry for that
attribute value, so `synth_xc7.ys.tmpl` translates it to Yosys' `logic_block`
for this run only; the RTL is unchanged.

No SRLs, DSPs or latches are inferred in any configuration (`check -assert`
passes; `scripts/audit.py` also checks for latch cells).

## 2. Totals (flattened, Yosys xc7)

| Configuration | LUT | FF | CARRY4 | MUXF7 / F8 | RAM32M | RAMB18E1 | DSP |
|---|---:|---:|---:|---:|---:|---:|---:|
| **PRECOMPUTE=1, distributed (default)** | **1243** | **1059** | 120 | 159 / 79 | **22** | 0 | 0 |
| PRECOMPUTE=0 (baseline), distributed | 1332 | 1059 | 112 | 218 / 79 | 22 | 0 | 0 |
| PRECOMPUTE=1, block | 1211 | 995 | 120 | 159 / 79 | 16 | **2** | 0 |
| PRECOMPUTE=0, block | 1300 | 995 | 112 | 218 / 79 | 16 | 2 | 0 |

xc7a35t capacity: 20 800 LUTs, 41 600 FFs, 50 RAMB36 (= 100 RAMB18). Default
configuration: ≈ 6.0 % of LUTs, ≈ 2.5 % of FFs. Each RAM32M occupies 4
LUTs of a SLICEM. Yosys reports RAM32M separately from the LUT totals; Vivado
counts them as "LUT as Memory" (22 × 4 = 88).

## 3. Per-module breakdown (hierarchical synthesis, default configuration)

Hierarchical synthesis keeps module boundaries, so the total is slightly
higher than the flattened one (no cross-boundary optimisation). Full tables
for three configurations: `synth/yosys/reports/module_breakdown.md`.

| Module | LUT | FF | CARRY4 | RAM32M | RAMB18E1 | What it became |
|---|---:|---:|---:|---:|---:|---|
| `sha256_message_schedule` | 193 | 64 | 8 | **16** | 0 | quad-port LUTRAM ring + σ0/σ1 + 4-operand adder + w0/w1 |
| `message_buffer` | 0 | 32 | 0 | **6** | 0 | SDP LUTRAM + output register |
| `sha256_constants_rom` | 32 | 32 | 0 | 0 | 0 | 32 × LUT6 ROM + output register |
| `sha256_round_function` | 222 | 0 | 24 | 0 | 0 | Σ/Ch/Maj LUTs + 32-bit adders |
| `sha256_compression_state` | 320 | 320 | 8 | 0 | 0 | a..h, p, k_cur + load/round mux + p adder |
| `sha256_final_accumulator` | 256 | 256 | 64 | 0 | 0 | 8 feed-forward adders; IV via FF set/reset (FDSE) |
| `digest_comparator` | 138 | 257 | 0 | 0 | 0 | reference register + equality tree (MUXF7/F8 146/73) |
| `sha256_padding_engine` | 58 | 104 | 10 | 0 | 0 | FSM, byte mux, packer, length counter |
| `sha256_round_controller` | 29 | 10 | 6 | 0 | 0 | FSM + round counter + address adders |
| `block_controller` | 11 | 6 | 0 | 0 | 0 | flags + pointers |
| `status_controller` | 8 | 5 | 0 | 0 | 0 | 2-bit FSM + error flags |
| `file_input_controller` | 6 | 1 | 0 | 0 | 0 | armed FF + gating |

Observations:

* **Memories are real memory primitives.** The 16-word ring costs 16 RAM32M
  (64 LUTs), against 512 FFs plus three 16:1 × 32-bit read multiplexers as
  plain registers. The two inspected open-source cores asynchronously reset
  their W arrays, which forces exactly that FF implementation (see
  `research_review.md`).
* **No accidental width growth:** every adder is exactly 32 bits (8 CARRY4
  per adder in the round, accumulator, schedule and p adder).
* **Comparator:** Yosys maps `~|(a ^ b)` over 256 bits to 137 LUT6 + 146
  MUXF7 + 73 MUXF8, whatever the coding style (XOR-reduce, `==`, per-word
  compare were all tried). A pure LUT6 tree needs about 43 + 8 LUT6, so this
  is a Yosys mapping artefact. Check Vivado's number before optimising
  further.

## 4. Optimisation comparison

| Metric | Baseline (`PRECOMPUTE=0`) | Precompute (`PRECOMPUTE=1`) | Source |
|---|---:|---:|---|
| Word-level depth of the round path (`ltp` on coarse netlist) | **7** | **5** | `scripts/logic_depth.sh` |
| Round function LUTs (hierarchical) | 374 | 222 | module tables |
| Total LUTs (flat) | 1332 | 1243 | table 2 |
| CARRY4 (flat) | 112 | 120 | table 2 |
| Cycles per block | 68 | 68 | simulation |
| Digest | identical | identical | all regressions |

The precompute variant removes two 32-bit adders from the round's critical
chain (`h+K+W` is computed in the previous cycle from registered inputs),
and the K-ROM output no longer sits on the round path. Logic depth is a
**structural** proxy. Whether it turns into a higher Fmax on Artix-7 has to
be confirmed with the Vivado runs below; Vivado may rebalance the baseline's
5-operand adder.

Earlier optimisation step (same flow, before/after):

| Change | LUT | CARRY4 |
|---|---:|---:|
| H initialised at transaction start (removes `first ? IV : H` mux) + per-bank decode in `block_controller` | −34 | −16 |

## 5. Latency and throughput

| Quantity | Value | Status |
|---|---|---|
| Cycles per 512-bit block (core) | 68 (P0, P1, P2, 64 rounds, UPD) | measured in simulation (A13 + core TB) |
| Steady-state rate | 68.1 cycles/block = 7.5 bit/cycle | measured, 64 KiB stream |
| 256-byte file, start → done | 409 cycles | measured |
| Throughput | 512 × f_clk / 68 = 7.53 × f_clk[MHz] Mbit/s | formula; f_clk from Vivado |
| Example at 100 MHz | 753 Mbit/s; 256-B file in 4.09 µs | **estimate**: 100 MHz is the constraint target, not a measured Fmax |

## 6. Running Vivado (fill in the table)

```bash
# synthesis (out-of-context: ~530 top-level signals exceed the package I/O)
vivado -mode batch -source scripts/run_synth.tcl -tclargs 1 distributed distributed
vivado -mode batch -source scripts/run_synth.tcl -tclargs 0 distributed distributed
vivado -mode batch -source scripts/run_synth.tcl -tclargs 1 block block
# implementation + Fmax (repeat with a tighter period if WNS > 0)
vivado -mode batch -source scripts/run_impl.tcl -tclargs P1_distributed_distributed 10.0
vivado -mode batch -source scripts/run_impl.tcl -tclargs P0_distributed_distributed 10.0
```

Check in `build/<tag>/`:

* `ram_utilization.rpt`: the ring must appear as distributed RAM (RAM32M) and
  the buffer as distributed or block RAM, according to the parameter.
* `utilization_hier_synth.rpt`: per-module LUT/FF/LUTRAM/BRAM.
* `fmax.txt`: `Fmax = 1000 / (period − WNS)`.
* `critical_path_*.rpt`: expected to run from `a..h`/`p` through Σ1/Ch and
  the T1/T2 adders into `a`.
* The Tcl console prints `latches inferred = 0`.

| Config | LUT | LUTRAM | FF | BRAM | WNS @ 10 ns | Fmax | Critical path |
|---|---|---|---|---|---|---|---|
| P1 distributed | | | | | | | |
| P0 distributed | | | | | | | |
| P1 block | | | | | | | |
