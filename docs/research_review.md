# Research Review

Scope: SHA-256 hardware architectures relevant to an FPGA file-integrity checker
(iterative vs. pipelined, message-schedule design, round critical path,
memory usage). Every entry below was checked against a primary or bibliographic
source in Nov 2026; repository facts come from cloning the repository and
reading its files and GitHub metadata. Where a detail could not be verified it
is marked *not verified* rather than filled in.

Standard: **NIST FIPS PUB 180-4, Secure Hash Standard** —
<https://csrc.nist.gov/pubs/fips/180-4/upd1/final> (padding sec. 5.1.1,
parsing 5.2.1, IV 5.3.3, constants 4.2.2, computation 6.2.2).

## 1. Papers

| Paper | Year | Architecture | Main optimisation | Reported result | Limitations / notes | Relevance to this project |
|---|---|---|---|---|---|---|
| M. Yao, Z. Xue, H. Li, S. Shen, "An optimized hardware implementation of SHA-256 round computation", *The Computer Journal* 68(4):355–359, doi:10.1093/comjnl/bxae116 | 2025 | Iterative, rearranged round | Critical path split into two addition stages; multi-operand adder replaced by a **4-2 compressor** | 366 MHz, 1990 Mbit/s, 1.86 Mbit/s per slice | FPGA device family *not verified* from the abstract | Confirms the round's multi-operand addition is *the* critical path → motivates our `PRECOMPUTE` option |
| L. D. Franck et al., "Custom ASIC Design for SHA-256 Using Open-Source Tools", *Computers* (MDPI) 13(1):9 | 2024 | ASIC accelerator | Synthesis-option exploration with an open-source EDA flow | Full RTL→layout with open tools | ASIC, not FPGA | Shows the same RTL style can be carried to an open ASIC flow |
| H. L. Pham, T. H. Tran, T. D. Phan, V. T. D. Le, D. K. Lam, Y. Nakashima, "Double SHA-256 Hardware Architecture With Compact Message Expander for Bitcoin Mining", *IEEE Access* 8:139634–139646, doi:10.1109/ACCESS.2020.3012581 | 2020 | Fully unrolled + resource sharing (double SHA-256) | **Compact message expander** exploits fixed input structure | Removes ≥ 9.68 % of 32-bit XORs, 16.49 % of adders, 16.79 % of registers vs. prior work | Specialised to fixed-format mining inputs; not applicable to arbitrary files | Message-expander cost matters; we minimise it differently (16-word LUTRAM ring) |
| "Power-Efficient ASIC Implementation of Double SHA-256 for Proof of Work Mining", *ELEKTRIKA* 24(1):41–46 | 2025 | Double SHA-256 (CME-based) | Design-space exploration; optimised message scheduler; power/performance trade-off | ASIC power study | Mining-specific | Message scheduler is a power/area hotspot |
| "SHA-256 Hardware Proposal for IoT Devices in the Blockchain Context", *Sensors* 24(12):3908, doi:10.3390/s24123908 | 2024 | Multi-core (16 parallel iterative cores) | Parallel independent messages | ≈ 1.4 Gbit/s with 16 cores, Virtex-6 xc6vlx240t | Parallelism only helps *independent* messages | Single-file integrity cannot use inter-block parallelism (chaining) — documented limitation |
| H. E. Michail, G. S. Athanasiou, V. Kelefouras, G. Theodoridis, C. E. Goutis, "On the Exploitation of a High-throughput SHA-256 FPGA Design for HMAC", *ACM TRETS*, doi:10.1145/2133352.2133354 | year not re-verified | Unrolled + pipelined | Throughput/area optimisation, HMAC | Reports > 11 Gbit/s after P&R on Virtex-6 | Pipelining needs many independent messages | Unrolling/pipelining kept as *optional* future work, not default |
| "Improving SHA-2 Hardware Implementations", CHES 2006, LNCS, doi:10.1007/11894063_24 | 2006 | Iterative | Data re-scheduling / precomputation of round terms | — (figures not re-verified) | Older devices | Origin of the "compute h+K+W one cycle early" idea used by `PRECOMPUTE=1` |
| L. Dadda, M. Macchetti, J. Owen, "The Design of a High Speed ASIC Unit for the Hash Function SHA-256 (384, 512)", DATE 2004 | 2004 | ASIC, pipelined | Carry-save adders, delay balancing | — (figures not re-verified) | ASIC-oriented | CSA ideas; on 7-series the CARRY4 chain makes plain adders competitive |

Excluded: a 2023 Zenodo-hosted Spartan-6 paper reports "2659.42 Gbit/s" at
83.33 MHz from 505 slices. That figure is physically implausible (it exceeds
512 bit × 83.33 MHz by four orders of magnitude), so it is not used.

## 2. GitHub implementations (cloned and inspected)

| Repository | Licence | Last push | Architecture | Padding? | Memory style (inspected RTL) | Known limitations | Relevance |
|---|---|---|---|---|---|---|---|
| [secworks/sha256](https://github.com/secworks/sha256) | BSD-2-Clause | 2025-12-15 | Iterative core (`sha256_core`, `sha256_w_mem`, `sha256_k_constants`), 512-bit block input, 32-bit bus wrapper | **No** (README: caller must pad) | `w_mem[0:15]` **asynchronously reset** (`negedge reset_n`) → forced into flip-flops | README: Cyclone IV 1813 regs, 74 MHz, 66-cycle latency | Mature reference for the iterative structure; our ring is LUTRAM instead of 512 FFs |
| [WangXuan95/FPGA-SHA-Family](https://github.com/WangXuan95/FPGA-SHA-Family) | GPL-3.0 | 2023-09-14 | Byte AXI-Stream input, SHA-1/224/256/384/512 | **Yes** | `buff[0:63]` (bytes) and `w[0:15]` **asynchronously reset** → FFs | README (Artix-7 xc7a35ticsg324-1): SHA-256 = 1284 LUT, 2149 FF | Closest functional match (streaming + padding); our design keeps both memories in LUTRAM |
| [controlpaths/sha256](https://github.com/controlpaths/sha256) | none in repo | 2025-06-22 | AXI4-Stream core + AXI4-Lite + XDMA Python driver | Single block only | — | README: **data up to 55 bytes** (one block) | Shows a host/driver flow; not usable for files > 55 B |
| [jkiv/shapool-core](https://github.com/jkiv/shapool-core) | BSD-3-Clause | 2021-06-13 | Bitcoin-mining double SHA-256 on iCE40 (`sha_unit`, `sha_round`, combinational `w_expand`) | Fixed format | — | Mining-specific, iCE40 | Example of a small combinational expander module |
| [archlab-naist/Double-CME-SHA256](https://github.com/archlab-naist/Double-CME-SHA256) | none in repo | 2020-03-23 | RTL of the CME double-SHA-256 (prototype / proposed / optimised pipeline) | Fixed format | Separate block and digest memories | No README/licence; mining-specific | Companion code to Pham et al. 2020 |
| [asinghani/crypto-accelerator-chip](https://github.com/asinghani/crypto-accelerator-chip) | Apache-2.0 | 2021-01-13 | SHA-256 + AES accelerator for a Caravel/OpenLane (sky130) chip | — | — | ASIC shuttle project | Open ASIC integration example |

## 3. Lessons adopted

1. **Iterative core, one round per cycle** is the right default for a single
   file: chaining makes block j depend on block j−1, so pipelining or
   multi-core designs (Michail, Sensors 2024) only help many independent
   messages.
2. **The round's multi-operand addition is the critical path** (Yao 2025,
   Chaves-style rescheduling). We make the precomputation of `h + K[t] + W[t]`
   a parameter (`PRECOMPUTE`) and keep the baseline for comparison.
3. **Do not reset datapath memories.** Both open cores that we inspected
   reset their 16-word schedule asynchronously, which prevents LUTRAM
   inference. Our ring and message buffer have no reset, so they map to RAM32M
   / RAMB18E1 (see `synthesis_report.md`).
4. **Padding belongs in hardware for a file checker** (WangXuan95 has it,
   secworks/controlpaths do not). Ours is a streaming byte engine that never
   stores the padded message.
5. **A 64-word W memory (Option A) is a poor fit for BRAM**: each cycle needs
   W[t−2], W[t−7], W[t−15], W[t−16] (4 reads) plus 1 write, while a BRAM has 2
   ports. The 16-word ring (Option B) running two rounds ahead needs only two
   independent reads plus one read/write port (the third operand, W[t], is
   already in a register), which fits a RAM32M quad-port LUTRAM.
