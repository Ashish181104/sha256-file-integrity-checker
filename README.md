# SHA-256 File-Integrity Checker in Verilog

![Verilog-2005](https://img.shields.io/badge/HDL-Verilog--2005-1e7a72)
![Python](https://img.shields.io/badge/tests-Python%203%20%2B%20hashlib-2f5d9e)
![Regression](https://img.shields.io/badge/regression-40%2F40%20vectors%20%C3%97%204%20configs-brightgreen)
![Mutation](https://img.shields.io/badge/mutation%20testing-12%2F12%20caught-brightgreen)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

A synthesizable hardware **SHA-256 file-integrity checker** (FIPS 180-4).
It streams a file of **any length** in over AXI4-Stream, pads it in hardware,
hashes it with an iterative 64-round core (**68 clock cycles per 512-bit
block**), compares the 256-bit digest with a reference digest in one fixed
cycle, and reports a one-cycle `done` pulse with `match = 1` (file unchanged)
or `match = 0` (file modified).

<p align="center">
  <img src="docs/vivado/view_03_spec256_done_match1_3.2-4.4us.png" alt="Vivado xsim: done pulse with match = 1" width="900">
  <br><sub>AMD Vivado xsim: the 256-byte file finishes, <code>done</code> pulses for one cycle and <code>match = 1</code>; the next file starts.</sub>
</p>

**Author:** Ashish Kumar Kashyap
**Problem statement:** RTL RUSH 2026, Problem 01 (Cryptographic Hardware): *Design and Verification of a SHA-256 File-Integrity Checker in Verilog HDL*
**Languages:** Verilog-2001/2005 for RTL and testbenches (no SystemVerilog), Python 3 for test vectors and independent checking
**Tools:** AMD Vivado (elaboration, xsim), Icarus Verilog, cocotb, Verilator (lint), Yosys

---

## Contents

1. [Results at a glance](#results-at-a-glance)
2. [Architecture](#architecture)
3. [How a file of any size is handled](#how-a-file-of-any-size-is-handled)
4. [Interface](#interface)
5. [Simulation results (Vivado xsim)](#simulation-results-vivado-xsim)
6. [Quick start](#quick-start)
7. [Check your own file (with a tampered copy)](#check-your-own-file-with-a-tampered-copy)
8. [Verification](#verification)
9. [Synthesis](#synthesis)
10. [Repository layout](#repository-layout)
11. [Limitations and applications](#limitations-and-applications)
12. [References](#references)

---

## Results at a glance

| Item | Result |
|---|---|
| Correctness | 40 test vectors × 4 configurations: **160/160 pass**; every digest re-checked independently with Python `hashlib` |
| Assertion monitors | 15 plain-Verilog monitors, **22,970 checks per run, 0 failures** |
| Bug detection | **12/12** injected design bugs caught (mutation testing) |
| Vivado xsim | Same system testbench in Vivado: 40/40 pass (screenshots in [`docs/vivado/`](docs/vivado/)) |
| Speed | **68 cycles per 512-bit block**; 256-byte file = **409 cycles** from `start` to `done` |
| File size | **0 bytes to 2³² − 1 bytes** (≈ 4 GiB) with the default 32-bit length counter |
| Area (Yosys, xc7) | 1243 LUT, 1059 FF, 120 CARRY4, 22 RAM32M (default configuration) |
| Fmax | **Not measured yet** (scripts provided; see [Synthesis](#synthesis)) |

---

## Architecture

```mermaid
flowchart LR
    SRC["AXI4-Stream bytes<br/>tdata / tvalid / tlast"] --> FIC["file_input_controller<br/>1 byte per clock"]
    FIC --> PAD["sha256_padding_engine<br/>0x80, zeros, 64-bit length"]
    PAD -->|32-bit words| MB[("message_buffer<br/>2 x 512-bit ping-pong")]
    PAD -->|commit| BC["block_controller<br/>full / free per half"]
    BC -->|blk_avail / release| CORE
    MB -->|1 word per clock| CORE
    subgraph CORE["sha256_core: 68 clocks per block"]
        RC["round_controller<br/>FSM + counter t"]
        ROM["constants_rom<br/>K[0..63]"]
        MS["message_schedule<br/>W[t], 16-word ring"]
        RF["round_function<br/>Sigma, Ch, Maj"]
        CS["compression_state<br/>a..h, p = h+K+W"]
        FA["final_accumulator<br/>H0..H7 = digest"]
    end
    CORE -->|digest 256 bits| CMP["digest_comparator<br/>XOR + OR, 1 clock"]
    REF["ref_digest"] --> CMP
    CORE -->|msg_final| ST["status_controller<br/>IDLE BUSY CMP DONE"]
    ST -->|compare| CMP
    CMP --> OUT["match"]
    ST --> OUT2["done / busy / error"]
```

| # | Module | Role |
|---|---|---|
| 1 | `sha256_file_integrity_top` | Structural top level: wires the blocks below |
| 2 | `file_input_controller` | AXI4-Stream slave: accepts bytes only inside a transaction, back-pressure through `tready` |
| 3 | `sha256_padding_engine` | Streaming FIPS 180-4 padding (`0x80`, zeros, 64-bit bit length), packs 4 bytes into a 32-bit word |
| 4 | `message_buffer` | 2 × 512-bit ping-pong RAM (LUT-RAM or block RAM), registered read |
| 5 | `block_controller` | Full/free flag per buffer half, write/read pointers (2-entry block FIFO) |
| 6 | `sha256_core` | Structural: the iterative compression engine below |
| 7 | `sha256_round_controller` | Block FSM (IDLE, P0, P1, P2, RND × 64, UPD), round counter, all addresses |
| 8 | `sha256_constants_rom` | K[0..63], synchronous ROM |
| 9 | `sha256_message_schedule` | W[t] from a 16-word ring (RAM32M), runs two rounds ahead |
| 10 | `sha256_round_function` | Σ0, Σ1, Ch, Maj, T1, T2 (combinational) |
| 11 | `sha256_compression_state` | Registers a..h and the precomputed p = h + K[t] + W[t] |
| 12 | `sha256_final_accumulator` | H0..H7: IV at start, H ← H + a..h after every block (holds the digest) |
| 13 | `digest_comparator` | 256-bit XOR + OR-reduction, constant-time `match` |
| 14 | `status_controller` | Transaction FSM IDLE → BUSY → CMP → DONE; `busy`, `done`, sticky `error` |

### 68 clock cycles per block

```mermaid
stateDiagram-v2
    direction LR
    [*] --> IDLE
    IDLE --> P0: blk_avail
    P0 --> P1: read M[0]
    P1 --> P2: read M[1], K[0]
    P2 --> RND: a..h = H, p = H7+K0+W0
    RND --> RND: t < 63 (one round per clock)
    RND --> UPD: t = 63
    UPD --> P0: next block waiting
    UPD --> IDLE: no block waiting
```

| Phase | P0 | P1 | P2 | RND | UPD | Total |
|---|:-:|:-:|:-:|:-:|:-:|:-:|
| Clock cycles | 1 | 1 | 1 | 64 | 1 | **68** |

`3 (prefetch: the buffer and ROM have a 1-cycle read latency) + 64 (one round per clock) + 1 (H ← H + a..h) = 68`.
After the last block, start → done ≈ **68·N + 69** cycles (N = number of 512-bit blocks).

### Hardware techniques used

| Technique | Where | Why |
|---|---|---|
| AXI4-Stream valid/ready handshake | input | standard interface, back-pressure without losing bytes |
| Byte-serial streaming padding | padding engine | any file length with fixed hardware; the padded message is never stored |
| Ping-pong double buffer | message buffer + block controller | input of block n+1 overlaps hashing of block n |
| Iterative core (1 round/clock) | SHA-256 core | one round circuit reused 64 times: small area |
| 16-word circular schedule in RAM32M | message schedule | 64 words W[t] from 16 stored words; maps to LUT-RAM, not 512 flip-flops |
| Precompute p = h + K + W one cycle early | compression state | shorter round critical path (7 → 5 word operators) |
| Accumulator registers (Merkle–Damgård) | final accumulator | chains blocks; H itself is the digest |
| XOR + OR-reduction comparator | digest comparator | fixed one-cycle compare, no early exit |
| Moore FSM outputs | status controller | `done` is exactly one cycle and glitch-free |

More detail: [`docs/architecture.md`](docs/architecture.md).

---

## How a file of any size is handled

1. **Streaming:** bytes enter one per clock. Only two blocks (128 bytes) are ever buffered, so a 10-byte and a 1 GB file use the same hardware.
2. **End of file:** marked by `s_axis_tlast`; the length is not needed in advance.
3. **Length:** a 32-bit counter `len` counts **bytes**; the padding writes the **bit** length `8·len` (a 3-bit left shift, `{len, 3'b000}`) as a 64-bit big-endian number in the last 8 bytes.
4. **Padding:** after `tlast` the engine emits `0x80`, then `0x00` until byte position 56 of a block, then the 8 length bytes. If they do not fit, it continues into one more block automatically:

$$k = (55 - L) \bmod 64 \ \text{zero bytes}, \qquad N = \left\lfloor \frac{L+8}{64} \right\rfloor + 1 \ \text{blocks}$$

Example: `hello.txt` = `hello world` (11 bytes) becomes exactly one 64-byte block:

| Words | Bytes | Meaning |
|---|---|---|
| W0 – W2 | `68656c6c 6f20776f 726c64`**`80`** | "hello world" + the `0x80` end marker |
| W3 – W13 | `00000000` × 11 | 44 zero bytes |
| W14 – W15 | `00000000 00000058` | length = 11 × 8 = **88 bits** = `0x58` |

| Limit | Value |
|---|---|
| Smallest file | 0 bytes: one beat with `tkeep = 0`, `tlast = 1` → `e3b0c442…b855` |
| Largest file | 2³² − 1 bytes with `LEN_W = 32` (parameter, up to 60); longer files set `error[1]` |
| Time | grows linearly, ≈ 68·N + 69 cycles |

Measured start-to-done latency (simulation logs in `sim/`, no input gaps):

| File size | Blocks N | Cycles | 68·N + 69 |
|---:|:-:|---:|---:|
| 0 B (empty) | 1 | 138 | 137 |
| 3 B ("abc") | 1 | 135 | 137 |
| 55 B | 1 | 136 | 137 |
| 56 B | 2 | 205 | 205 |
| 64 B | 2 | 205 | 205 |
| 128 B | 3 | 271 | 273 |
| 256 B | 5 | 409 | 409 |
| 1024 B | 17 | 1224 | 1225 |
| 4095 B | 65 | 4487 | 4489 |

---

## Interface

| Port | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | Single clock |
| `rst` | in | 1 | Synchronous, active-high (control state only) |
| `start` | in | 1 | One-cycle pulse, accepted when `busy == 0` |
| `ref_digest` | in | 256 | Expected digest, captured with `start` |
| `s_axis_tdata` | in | 8 | File byte (stream order = file order) |
| `s_axis_tkeep` | in | 1 | 1 = byte present; 0 only together with `tlast` (empty file) |
| `s_axis_tlast` | in | 1 | Last byte of the file |
| `s_axis_tvalid` | in | 1 | Beat valid |
| `s_axis_tready` | out | 1 | Ready; 0 outside a transaction or while both buffer halves are full |
| `digest` | out | 256 | {H0..H7}, valid at `done`, stable until the next `start` |
| `done` | out | 1 | Exactly one cycle per file |
| `match` | out | 1 | `digest == ref_digest`; 0 while busy, held after `done` |
| `busy` | out | 1 | Transaction in progress |
| `error` | out | 3 | Sticky: [2] start while busy, [1] length overflow, [0] `tkeep = 0` without `tlast` |

Parameters: `PRECOMPUTE` (0/1), `NBANKS`/`BANK_W`, `BUF_RAM_STYLE` and `ROM_STYLE`
(`"distributed"` / `"block"`), `LEN_W` (maximum file = 2^LEN_W − 1 bytes, default 32).

---

## Simulation results (Vivado xsim)

All waveforms below are original AMD Vivado xsim screenshots. The run uses
[`tb/tb_sha256_view.v`](tb/tb_sha256_view.v), which runs the unchanged system testbench and
shows only the result signals. Two files are checked back to back:

| # | File | Content | Reference digest | Expected |
|:-:|---|---|---|:-:|
| 1 | `spec_256` | 256 bytes `00 01 02 … ff` | `40aff2e9d2d8922e…bf944880` | match |
| 2 | `spec_256_tampered` | same file, byte 100 flipped (`0x64` → `0x65`) | same reference | **mismatch** |

`test_name` is shown in hex (`737065635f323536` = "spec_256"); set its radix to ASCII to read the name.
`file_bytes = 0x100` = 256 bytes, clock period 10 ns.

### 1. Start and first block (0 – 1.4 µs)

![Start and block 1](docs/vivado/view_01_spec256_start_block1_0-1.4us.png)

`start` is accepted, `busy` goes high and `digest` holds the initial value
`6a09e667 bb67ae85 …` (the SHA-256 IV). After the first 64 bytes are hashed (≈ 1.38 µs) it
changes to `fc99a2df…`.

### 2. Last byte of the file (2.1 – 3.3 µs)

![Blocks 2 and 3, last byte](docs/vivado/view_02_spec256_blocks2-3_last_byte_2.1-3.3us.png)

The chaining value moves on block by block (`593253ad…` → `2bed68b9…`). `last_byte` pulses at
≈ 2.72 µs when byte 255 (with `tlast`) is accepted; the hardware then appends the padding block
by itself.

### 3. Result for the original file: `match = 1` (3.2 – 4.4 µs)

![Done with match = 1](docs/vivado/view_03_spec256_done_match1_3.2-4.4us.png)

After block 5 the digest becomes `40aff2e9…`, equal to `ref_digest`. `done` pulses for exactly
one cycle (≈ 4.13 µs) with **`match = 1`**. The held results update: `result_no = 1`,
`result_match = 1`, `result_digest = 40aff2e9…`, `match_history = 0001`, `files_matched = 1`.
The next `start` follows immediately.

### 4. Tampered copy starts (4.6 – 5.8 µs)

![Tampered copy, block 1](docs/vivado/view_04_tampered_start_block1_4.6-5.8us.png)

`test_name` now reads "spec_256_tampered". The digest restarts at the IV and after block 1 is
again `fc99a2df…`: byte 100 lies in block 2, so block 1 is identical.

### 5. The digests diverge (5.8 – 6.9 µs)

![Digest diverges](docs/vivado/view_05_tampered_digest_diverges_5.8-6.9us.png)

After block 2 the tampered file gives `00e481a5…` instead of `593253ad…`: one flipped bit
changes the whole chaining value (avalanche effect). `last_byte` pulses at ≈ 6.84 µs.

### 6. Result for the tampered copy: `match = 0` (7.1 – 8.3 µs)

![Done with match = 0](docs/vivado/view_06_tampered_done_match0_7.1-8.3us.png)

The digest steps through `aecc3b2e…` and `fd972f49…` to the final value; `done` pulses at
≈ 8.25 µs with **`match = 0`**, and `result_match` falls from 1 to 0: the modification is detected.

### Summary of the run

| Block | H after block, original | H after block, tampered |
|:-:|---|---|
| start (IV) | `6a09e667…` | `6a09e667…` |
| 1 | `fc99a2df…` | `fc99a2df…` |
| 2 | `593253ad…` | `00e481a5…` |
| 3 | `2bed68b9…` | `aecc3b2e…` |
| 4 | `b3faf2c3…` | `fd972f49…` |
| 5 (padding) | **`40aff2e9…`** = reference → `match = 1` | different → **`match = 0`** |

| | Original | Tampered |
|---|:-:|:-:|
| `done` | ≈ 4.13 µs | ≈ 8.25 µs |
| `match` | **1** | **0** |
| `error` | 000 | 000 |
| Latency | 409 cycles | 408 cycles |

<details>
<summary>Full system-testbench view (all testbench variables) and the elaborated RTL schematic</summary>

**Elaborated RTL schematic** of `sha256_file_integrity_top` (7 cells, 533 I/O ports):

![Vivado RTL schematic](docs/vivado/vivado_rtl_schematic_top.png)

Same run with every testbench variable in the wave window:

| Window | Screenshot | What to look at |
|---|---|---|
| 0–1.6 µs | [xsim_01](docs/vivado/xsim_01_start_and_block1_0-1.6us.png) | `start`, bytes streaming, `digest` IV → `fc99a2df…` after block 1 |
| 1.5–3.0 µs | [xsim_02](docs/vivado/xsim_02_blocks2-4_tlast_1.5-3.0us.png) | `tready` dip (back-pressure), `tlast` on byte `ff`, H after blocks 2–4 |
| 2.9–4.5 µs | [xsim_03](docs/vivado/xsim_03_done_match1_2.9-4.5us.png) | one-cycle `done` with `match = 1`, next file starts |
| 3.8–5.4 µs | [xsim_04](docs/vivado/xsim_04_tampered_start_3.8-5.4us.png) | tampered copy streaming in, H restarts at the IV |
| 6.7–8.3 µs | [xsim_05](docs/vivado/xsim_05_tampered_done_match0_6.7-8.3us.png) | `done` with `match = 0` |

</details>

Gate-level views of individual modules generated by Yosys are in
[`docs/schematics/`](docs/schematics/). How to read every signal: [`docs/waveforms.md`](docs/waveforms.md).

---

## Quick start

### Linux / WSL (open-source flow)

```bash
pip install cocotb                 # plus: iverilog, verilator, yosys
make vectors                       # 40 test vectors (python/generate_test_vectors.py)
make sim                           # full regression: 4 configs + unit tests + cocotb + hashlib re-check
make lint audit                    # Verilator lint, no-SystemVerilog / constant / latch audit
make yosys                         # xc7 synthesis estimates
make mutation                      # 12 injected bugs must all be caught
```

### Windows: Python in VS Code + simulation in Vivado

1. VS Code terminal: `py python\generate_test_vectors.py --outdir C:/demo_vectors`
2. Vivado: add `rtl/*.v` as design sources and `tb/tb_sha256_file_integrity.v` + `tb/sha256_checker_monitors.v` as simulation sources.
3. Set the generic `VEC_DIR = "C:/demo_vectors"` (Simulation Settings → Generics), then **Run Behavioral Simulation** and `run all`.
4. The Tcl console prints one `RESULT …` line per file and `ALL TESTS PASSED`.

For a clean wave window, set [`tb/tb_sha256_view.v`](tb/tb_sha256_view.v) as the simulation top:
it runs the same testbench unchanged and shows only the result signals
(`test_name`, `digest`, `ref_digest`, `match`, `done`, held results and a `match_history`).
Step-by-step guide: [`docs/getting_started.md`](docs/getting_started.md).

---

## Check your own file (with a tampered copy)

```bash
python3 python/file_to_vectors.py examples/hello.txt --outdir vectors --name hello --tamper 2
# then run the system testbench with VEC_DIR = "vectors"
```

`--tamper 2` adds a second test in which byte 2 is flipped (`0x6c` 'l' → `0x6d` 'm', "hemlo world")
while the **original** reference digest is kept, so the hardware must answer `match = 0`.
Real output of this example:

```
RESULT hello          len=11 digest=b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9 match=1 error=000 cycles=136
RESULT hello_tampered len=11 digest=184db51a3592a74c24a1ffbffe5368ade313ae32a82053065314f9526b48f2ca match=0 error=000 cycles=136
ALL TESTS PASSED
```

Cross-check on Windows: `Get-FileHash examples\hello.txt -Algorithm SHA256` prints the same digest.
Full walkthrough: [`docs/test_any_file.md`](docs/test_any_file.md).

---

## Verification

| Item | Result |
|---|---|
| System TB, 40 vectors × {PRECOMPUTE 0/1} × {distributed, block RAM} | 160/160 pass, 0 monitor failures |
| Independent `hashlib` re-check of every logged digest (`verify_digest.py`) | 160/160 |
| Core unit TB (Python-padded blocks), both variants | 39/39 each, every block exactly 68 cycles |
| Padding unit TB with random back-pressure | 40/40 |
| Datapath unit TB (ROM + schedule + round function) | 39/39 |
| Directed error cases (illegal beat, start while busy, empty file) | pass |
| cocotb: NIST, boundary lengths, tamper, random, 64 KiB, resets, protocol errors, length limit | all pass |
| Mutation testing | 12/12 bugs detected |
| Static audit (constants, no SystemVerilog, lint, latches) | pass |

Test vectors include the NIST examples, every padding boundary (0, 1, 55, 56, 63, 64, 119, 120, 127, 128 bytes),
1 KiB and 4 KiB − 1 files, the 256-byte specification file with its tampered copy, and 20 random files.
Expected digests always come from Python `hashlib`, never from the RTL.
Logs are in [`sim/`](sim/); details in [`docs/verification_report.md`](docs/verification_report.md).

---

## Synthesis

Yosys `synth_xilinx -family xc7` (estimates, not Vivado):

| Configuration | LUT | FF | CARRY4 | RAM32M | RAMB18E1 |
|---|---:|---:|---:|---:|---:|
| PRECOMPUTE=1, distributed (default) | 1243 | 1059 | 120 | 22 | 0 |
| PRECOMPUTE=0, distributed | 1332 | 1059 | 112 | 22 | 0 |
| PRECOMPUTE=1, block | 1211 | 995 | 120 | 16 | 2 |

**Out-of-context implementation.** The top level has 533 ports (256-bit reference in,
256-bit digest out), more than any small FPGA package. A normal Vivado run fails in
placement (`[Place 30-415] IO Placement failed due to overutilization`), so the design is
synthesized and implemented out-of-context as an IP block:

```tcl
vivado -mode batch -source scripts/run_synth.tcl -tclargs 1 distributed distributed
vivado -mode batch -source scripts/run_impl.tcl  -tclargs P1_distributed_distributed 10.0
```

Timing (Fmax) has not been measured yet; throughput = 512 bits × f_clk / 68.
Details: [`docs/synthesis_report.md`](docs/synthesis_report.md).

---

## Repository layout

```
rtl/            14 synthesizable Verilog-2005 modules
tb/             system TB, assertion monitors, unit TBs (core, padding, datapath),
                error-case TB, clean-view wrapper (tb_sha256_view.v), cocotb tests
python/         reference_sha256.py, file_to_vectors.py, generate_test_vectors.py, verify_digest.py
scripts/        regression, figure generation, Vivado/Yosys flows, audit, mutation testing
constraints/    design.xdc (clock only, out-of-context)
synth/yosys/    synthesis template and reports
sim/            regression logs (evidence)
docs/           architecture, verification, synthesis, guides, FAQ
docs/vivado/    original Vivado schematic and xsim screenshots (view_*.png: result-signal view)
docs/schematics/ Yosys-generated RTL schematics of selected modules
examples/       hello.txt
```

---

## Limitations and applications

* Integrity, not authenticity: SHA-256 has no key, so the reference digest must come from a trusted
  source. Use HMAC or digital signatures to also prove who sent the file.
* One file at a time; the next `start` is accepted after `done`.
* Fmax and Vivado utilisation are not yet measured; no power or fault-injection hardening.
* Possible next steps: overlap the 3 prefetch cycles with the previous block (65 cycles/block),
  2× round unrolling, an AXI4-Lite register interface.

Typical uses of a hardware hash checker: firmware/OTA update checks, secure boot (verify the next
boot stage before running it), storage and backup integrity, download verification, and as the
hash engine inside signature schemes.

---

## References

* NIST FIPS PUB 180-4, *Secure Hash Standard*: <https://csrc.nist.gov/pubs/fips/180-4/upd1/final>
* M. Yao et al., "An optimized hardware implementation of SHA-256 round computation", *The Computer Journal* 68(4), 2025
* H. L. Pham et al., "Double SHA-256 Hardware Architecture With Compact Message Expander for Bitcoin Mining", *IEEE Access* 8, 2020
* L. D. Franck et al., "Custom ASIC Design for SHA-256 Using Open-Source Tools", *Computers* 13(1):9, 2024
* AMD UG901 (Vivado Synthesis), UG953 (7 Series Libraries Guide: RAM32M)

Comparison with published designs: [`docs/research_review.md`](docs/research_review.md).

## License

MIT, see [LICENSE](LICENSE). © 2026 Ashish Kumar Kashyap.
