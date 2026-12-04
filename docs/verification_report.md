# Verification Report

All results below were produced in this repository with the tools listed and
can be reproduced with `./scripts/run_all_sims.sh` (logs in `sim/`).
Nothing in this report was produced with Vivado; see `synthesis_report.md` for
the Vivado flow you need to run yourself.

## 1. Environment

| Tool | Version | Use |
|---|---|---|
| Icarus Verilog | 12.0 | All Verilog testbenches, compiled with **`-g2005`** (strict Verilog-2005) |
| cocotb | 2.1.0 (Python 3) | Scenario tests driven from Python, simulator = Icarus |
| Python `hashlib` | stdlib | **Independent reference**: every expected digest comes from it |
| Verilator | 5.020 | `--lint-only -Wall --default-language 1364-2005` |
| Yosys | 0.33 | Latch/loop/multi-driver checks, xc7 synthesis |

Language policy: RTL and testbenches are Verilog-2001/2005 only (no
SystemVerilog). `scripts/audit.py` enforces this, together with the constant,
lint and latch checks.

## 2. Reference independence

* Expected digests come only from `hashlib.sha256` (`generate_test_vectors.py`,
  cocotb tests). The four NIST example digests are additionally checked
  against their published values.
* `python/verify_digest.py` re-reads the logged RESULT lines, recomputes
  SHA-256 of the bytes that were streamed and compares. It trusts neither the
  RTL nor the testbench's own comparison.
* Unit testbenches use Python-padded words (`*.pad`), so the core is verified
  independently of the RTL padding engine.

## 3. Test inventory

### 3.1 Verilog system testbench (`tb/tb_sha256_file_integrity.v`)
40 vectors from `vectors/manifest.txt`, run back-to-back with 25 % random
TVALID bubbles:

| Group | Vectors |
|---|---|
| NIST / FIPS examples | empty, "abc", 448-bit (56 B, 2 blocks), 896-bit (112 B, 2 blocks) |
| Padding boundaries | 0, 1, 55, 56, 63, 64, 100, 119, 120, 127, 128, 256, 1024, 4095 bytes |
| Spec case | 256-byte file (00..FF): match; same file with byte 100 flipped and original reference: **mismatch** |
| Random | 20 random lengths (0–700 B), random content, seed 1 |

Per vector it checks all 256 digest bits, `match` against expectation,
`error == 0`, exactly one `done`, and `digest`/`match` stability for three
cycles after `done`.

### 3.2 Assertion monitors (`tb/sha256_checker_monitors.v`, plain Verilog)
Evaluated on every clock of the system test (22 970 checked cycles per run):

| ID | Property |
|---|---|
| A01 | `done` is a single-cycle pulse |
| A02 | `done` only while `busy` |
| A03 | `busy` falls right after `done` |
| A04 | `busy` rises only after `start` |
| A05 | no premature `done`: final block accumulated two cycles earlier |
| A06 | `digest`/`match` stable while idle |
| A07 | `TREADY` only inside a transaction |
| A08 | padding engine writes/commits only into a bank it owns |
| A09 | core reads/releases only a bank it owns |
| A10 | `msg_final` only inside a transaction |
| A11 | bank flags always form a FIFO window `[rptr, wptr)` |
| A12 | padding: length bytes only at positions 56–63, zero fill stops at 56, no byte into a busy bank, legal state |
| A13 | core: round counter idle outside rounds, every block exactly 68 cycles P0→UPD |
| A14 | a bank is never taken away from the core mid-block |
| A15 | `match` stays 0 until the result (no stale verdict) |

### 3.3 cocotb tests (`tb/cocotb/test_sha256_top.py`)
A Python background monitor also checks done width, done/busy relation and
TREADY outside a transaction.

| Test | Content |
|---|---|
| `test_nist_vectors` | 4 FIPS/NIST examples vs published digests |
| `test_padding_boundaries` | 30 lengths: 0–4, 54–57, 62–65, 100, 118–121, 127–129, 183, 184, 191, 192, 255–257, 1000, 1024 |
| `test_spec_case_and_tamper` | 256-byte file + byte flips at 0, 100, 255 (mismatch), back-to-back |
| `test_random_regression` | 60 random files up to 1500 B, bubble rates 0 / 30 / 80 % |
| `test_large_file` | 64 KiB continuous stream (1025 blocks) |
| `test_reset_idle_and_mid_transaction` | reset while idle, mid-stream, while compressing the last block, then clean transactions |
| `test_protocol_errors` | TKEEP=0 without TLAST (dropped + `error[0]`), start while busy (`error[2]`, reference kept), data before start (back-pressured), error clearing |
| `test_length_limit` | built with `LEN_W=8`: 255 bytes OK, 257 bytes → overflow bytes dropped, `error[1]` |

### 3.4 Unit testbenches
* `tb/tb_sha256_core.v`: core alone with a behavioural bank, 39 vectors
  (all expected-match vectors), checks digest and **68 cycles per block**.
* `tb/tb_sha256_padding.v`: padding engine alone with 30 % random `wr_ready`
  stalls. Checks every written word against Python padding, word indices,
  commit count and the `last` flag.

## 4. Results

| Run | Configuration | Result |
|---|---|---|
| System TB + monitors | PRECOMPUTE=1, distributed | 40/40 pass, 0 monitor failures, hashlib re-check 40/40 |
| System TB + monitors | PRECOMPUTE=0, distributed | 40/40, 0, 40/40 |
| System TB + monitors | PRECOMPUTE=1, block | 40/40, 0, 40/40 |
| System TB + monitors | PRECOMPUTE=0, block | 40/40, 0, 40/40 |
| Core unit TB | PRECOMPUTE=1 / 0 | 39/39 each |
| Padding unit TB | – | 40/40 |
| cocotb | default / PRECOMPUTE=0 / block+block | 7 pass, 1 skip (length test needs small LEN_W) |
| cocotb | LEN_W=8 | 3 pass (NIST, protocol, length limit), 5 skipped (need > 255 B) |
| Static audit | `scripts/audit.py` | 62/62 checks pass |

### Measured performance (simulation cycles, PRECOMPUTE=1)

| Message | Blocks | Start→done (no input bubbles) |
|---|---:|---:|
| 0 B | 1 | 138 cycles |
| 3 B ("abc") | 1 | 135 |
| 55 B | 1 | 136 |
| 56 B / 64 B / 119 B | 2 | 205 |
| 120 B | 3 | 271 |
| **256 B (spec)** | **5** | **409** |
| 1024 B | 17 | 1224 |
| 4095 B | 64 | 4487 |
| 64 KiB (cocotb) | 1025 | 69 777 → **68.1 cycles/block** |

Steady-state throughput is 512 bits / 68 cycles = **7.5 bits per clock**. In
Mbit/s it is 7.53 × f_clk[MHz]. f_clk is **not measured here**; it comes from
the Vivado run.

## 5. Mutation testing (does the testbench catch bugs?)

`python3 scripts/mutation_test.py` injects 12 single-line RTL bugs into a
temporary copy of the final RTL and runs the system TB + monitors on each.
Result (`sim/mutation_results.txt`): **12/12 killed**.

| # | Injected bug | Vectors passing | Detected by |
|---|---|---|---|
| M1 | σ0 uses SHR4 instead of SHR3 | 1/40 | digest checks |
| M2 | length field in bytes, not bits | 3/40 | digest checks |
| M3 | e' = d + T2 | 1/40 | digest checks |
| M4 | IV never loaded | 0/40 | digest checks |
| M5 | `done` two cycles wide | 1/40 | A01, A03, A05 + TB |
| M6 | comparator stuck at 1 | 39/40 | tampered-file vector |
| M7 | no stall after block commit | **40/40** | **only monitor A12** |
| M8 | TREADY asserted while idle | **40/40** | **only monitor A07** |
| M9 | bank released early | – | deadlock → timeout (A09/A14 fire before it) |
| M10 | block skips the P0 prefetch | – | timeout (A13 fires before it) |
| M11 | `match` not cleared at start | **40/40** | **only monitor A15** (added after this mutant first survived) |
| M12 | wrong schedule ring tap | 1/40 | digest checks |

M7, M8 and M11 give correct digests on every vector, yet each is a real
protocol or ownership defect. That is why the monitors matter.

## 6. Gaps (stated plainly)

* **No formal proof.** An earlier SymbiYosys-style flow was removed because the
  project is restricted to Verilog + Python (formal `assert`/`assume` are
  SystemVerilog constructs). The same properties are now simulation monitors,
  so they are checked on the stimulus only, not exhaustively.
* **No Vivado simulation or gate-level (post-route) simulation was run** in
  this environment. `scripts/run_sim.tcl` runs the same Verilog testbench in
  xsim.
* Maximum length `2^32 − 1` bytes was not simulated end-to-end (impractical).
  The overflow logic is verified with `LEN_W=8`, which uses the same RTL.
* No coverage database (Icarus has none). Coverage is argued from the test
  inventory above and the mutation results.
