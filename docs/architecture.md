# Architecture

## 1. Overview

```mermaid
flowchart LR
    SRC[AXI4-Stream bytes<br/>tdata/tkeep/tlast] --> FIC[file_input_controller<br/>handshake, protocol errors]
    FIC --> PAD[sha256_padding_engine<br/>byte FSM + word packer]
    PAD -- 32-bit word writes --> MB[(message_buffer<br/>2 x 16 x 32<br/>RAM32M or RAMB18E1)]
    PAD -- commit / last --> BC[block_controller<br/>bank ownership]
    BC -- avail / release --> CORE
    MB -- sync read, 1 cycle --> CORE[sha256_core<br/>68 cycles / block]
    CORE -- digest 256 b --> CMP[digest_comparator<br/>XOR + OR reduce]
    REF[ref_digest] --> CMP
    CMP --> ST[status_controller<br/>done / match / busy / error]
    ST -- start_accept --> FIC & PAD & CORE & CMP
```

Single clock `clk`. `rst` is synchronous and active-high and resets **control
state only**. Datapath memories and registers (message buffer, schedule ring,
a..h, H, ROM output) are never reset, because a reset input stops Vivado and
Yosys from mapping them onto LUTRAM/BRAM, and every one of them is written
before it is read.

## 2. Module hierarchy and intended hardware

```mermaid
flowchart TD
    TOP[sha256_file_integrity_top] --> FIC[file_input_controller]
    TOP --> PAD[sha256_padding_engine]
    TOP --> BC[block_controller]
    TOP --> MB[message_buffer]
    TOP --> CORE[sha256_core]
    TOP --> CMP[digest_comparator]
    TOP --> ST[status_controller]
    CORE --> RC[sha256_round_controller]
    CORE --> MS[sha256_message_schedule]
    CORE --> ROM[sha256_constants_rom]
    CORE --> RF[sha256_round_function]
    CORE --> CS[sha256_compression_state]
    CORE --> FA[sha256_final_accumulator]
```

| Module | Hardware purpose | Intended primitive(s) on Artix-7 |
|---|---|---|
| `file_input_controller` | AXIS slave, transaction gating, illegal-beat filter | 1 FF + a few LUTs |
| `sha256_padding_engine` | FIPS padding generated one byte per cycle, big-endian packing | small FSM, 6-bit position, LEN_W-bit length counter (CARRY4), 4:1 byte mux, 24-bit packer FFs |
| `message_buffer` | Ping-pong block buffer, 1 write + 1 registered read | **RAM32M** (distributed, default) or **RAMB18E1** (`BUF_RAM_STYLE="block"`) |
| `block_controller` | Bank full/empty flags, write/read pointers, `last` metadata | ~6 FFs, ~11 LUTs |
| `sha256_round_controller` | Block FSM (IDLE, P0, P1, P2, RND×64, UPD), round counter, address generation | ~10 FFs, ~30 LUTs |
| `sha256_message_schedule` | 16-word circular W ring, σ0/σ1, 4-operand expansion adder | **16 × RAM32M** (quad-port LUTRAM) + 64 FFs (w0, w1) + CARRY4 |
| `sha256_constants_rom` | K[0..63], registered output | **32 LUT6** ROM + 32 FFs (default) or **RAMB18E1** (`ROM_STYLE="block"`) |
| `sha256_round_function` | Σ0, Σ1, Ch, Maj, T1, T2, a', e' | LUT + CARRY4 adders, no registers |
| `sha256_compression_state` | a..h, `p = h+K+W` (precompute), `k_cur` (baseline) | 288 FFs used + load/round mux LUTs + one 3-input adder |
| `sha256_final_accumulator` | H0..H7: IV at transaction start, feed-forward add after each block | 256 FFs (IV loaded via FDSE/FDRE set/reset, no LUTs) + 8 × 32-bit CARRY4 adders |
| `digest_comparator` | Reference latch, fixed-depth `~|(digest ^ ref)` | 256 FFs + LUT reduction tree + 1 FF |
| `status_controller` | Transaction FSM, 1-cycle `done`, sticky errors | 2-bit state + 3 error FFs |

The `digest_register` and `message_buffer`/`block_controller` split in the
original prompt were reconsidered. H already holds the digest and stays
stable until the next `start`, so a separate 256-bit digest register would only
duplicate 256 FFs. `block_controller` is kept separate because it is a
different piece of hardware (a FIFO bookkeeping unit) from the RAM it manages.

## 3. External interface and protocol

| Port | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | Single clock |
| `rst` | in | 1 | Synchronous, active-high; resets control state |
| `start` | in | 1 | 1-cycle pulse; accepted only when `busy == 0` |
| `ref_digest` | in | 256 | Expected digest, must be valid in the `start` cycle (latched) |
| `s_axis_tdata` | in | 8 | File byte; stream order = file order |
| `s_axis_tkeep` | in | 1 | 1 = byte present. 0 only with `tlast` = end with no byte (empty file) |
| `s_axis_tlast` | in | 1 | Marks the final beat |
| `s_axis_tvalid` | in | 1 | Beat valid |
| `s_axis_tready` | out | 1 | 0 outside a transaction and when the write bank is busy |
| `digest` | out | 256 | {H0..H7}; valid from `done`, stable until next `start` |
| `done` | out | 1 | Exactly one cycle per transaction |
| `match` | out | 1 | `digest == ref_digest`; 0 while busy, valid at `done`, held |
| `busy` | out | 1 | High from the cycle after `start` until the cycle of `done` |
| `error` | out | 3 | Sticky, cleared by next `start`: [2] start while busy, [1] length overflow, [0] TKEEP=0 without TLAST |

Transaction: `start` (+`ref_digest`) → stream bytes (TLAST on the last one) →
`done` pulse with `digest`/`match`. Back-to-back transactions may start in the
cycle after `done`.

## 4. Padding engine

```
IDLE --msg_start--> DATA --last byte--> PAD80 --> ZERO ... --> LEN (8 bytes) --> IDLE
```

* One byte per cycle from a 4:1 source mux: file byte / `0x80` / `0x00` /
  length byte `bitlen[63-8*i -: 8]`.
* `pos` (6 bits) counts bytes inside the block; every 4th byte the packed
  word `{pack[23:0], byte}` is written (big-endian by construction). Byte 63
  commits the block to `block_controller` (`commit_last` = it was the LEN
  state).
* PAD80 goes straight to LEN when the next position is 56 (L mod 64 = 55).
  Otherwise ZERO runs until position 56, crossing into a new block if needed
  (L mod 64 ≥ 56 → two padding blocks).
* `commit` is registered, so the engine stalls for one cycle after each commit
  until `wr_ready` refers to the next bank. Monitor A12 caught a variant of the
  design that lacked this stall, even though all digests still matched.
* Length limit: `2^LEN_W − 1` bytes (default `LEN_W = 32` → 4 GiB − 1; maximum
  parameter value 60). Bytes beyond the limit are dropped and `error[1]` is set.
  The FIPS limit is 2^64 − 1 bits.

## 5. SHA-256 core timing (one block = 68 cycles)

The message schedule runs **two rounds ahead** of the compression so that both
`W[t]` and `W[t+1]` sit in registers, and the K ROM is read **one round
ahead** (registered output). Every value the round consumes is a register output.

| Cycle | State | message_buffer read | K-ROM read | schedule writes | w0 / w1 (during) | round regs |
|---|---|---|---|---|---|---|
| 0 | P0 | M[0] | – | – | – | – |
| 1 | P1 | M[1] | K[0] | slot 0 ← M[0] | – / – | – |
| 2 | P2 | M[2] | K[1] | slot 1 ← M[1] | – / W0 | a..h ← H, p ← H7+K0+W0, k_cur ← K0 |
| 3+t | RND t (t=0..63) | M[t+3] (t ≤ 12) | K[t+2] | slot (t+2)&15 ← W[t+2] | W[t] / W[t+1] | round t; p ← g+K[t+1]+W[t+1] |
| 67 | UPD | – | – | – | – | H ← H + a..h, release bank |

W[t+2] = M[t+2] for t ≤ 13, otherwise
`σ1(w0) + ring[(t+11)&15] + σ0(ring[(t+3)&15]) + ring[(t+2)&15]`. The last
read uses the write address, so the ring needs **2 read-only ports + 1
read/write port**, which is the RAM32M template.

From UPD the FSM goes directly to P0 if the next bank is already full. While
the core compresses bank n, the padding engine fills bank n+1 at one byte per
cycle (64 cycles + 1 stall). The input therefore keeps pace with the core
(68 cycles), and the measured steady-state rate is 68.1 cycles/block on a
64 KiB stream.

## 6. Option analysis

### Message schedule
| | Option A: 64-word W memory | Option B: 16-word ring (chosen) |
|---|---|---|
| Storage | 64 × 32 = 2 kbit | 16 × 32 = 512 bit |
| Ports per cycle | 4 reads (t−2, t−7, t−15, t−16) + 1 write | 2 reads + 1 read/write (W[t] from register) |
| BRAM fit | No (BRAM has 2 ports, sync read) | Not needed |
| LUTRAM fit | RAM64M has 3 read-only ports, so 4 reads need duplication | **RAM32M exactly** (16 primitives) |
| Control | simple index | modulo-16 addresses (4-bit adders) |

### K constants
| Style | Resources | Latency | Chosen |
|---|---|---|---|
| LUT ROM (`distributed`) | 32 LUT6 (one 6-input function per bit) + 32 FF | 1 (registered) | **default**: a BRAM would be 97 % empty |
| BRAM (`block`) | 1 RAMB18E1 | 1 | Option when LUTs are scarce |

### Message buffer
| Style | Resources (2 banks) | Chosen |
|---|---|---|
| `distributed` | 6 × RAM32M + 32 output FF | **default** (1 kbit is far below BRAM size) |
| `block` | 1 RAMB18E1 (SDP) | Use for deeper buffering (`NBANKS` 8+), e.g. bursty DMA sources |

## 7. Optimisations implemented

| Optimisation | Expected benefit | Hardware cost | Measured (Yosys, xc7) | Verification risk |
|---|---|---|---|---|
| `PRECOMPUTE=1`: p = h+K+W one cycle early | Round path 7 → 5 chained word operators; ROM read leaves the path | +1 × 32-bit 3-input adder, p register | Flat totals: 1243 vs 1332 LUT (−89); round function 222 vs 374 LUT; logic depth 5 vs 7 | Low: both variants pass every test |
| Ring in LUTRAM (no reset) | 512 FFs + 3 × 16:1 × 32 muxes → 16 RAM32M | none | 16 RAM32M, 64 FFs in the schedule | Low |
| H initialised at transaction start (no `first ? IV : H` mux) | Removes a 256-bit constant mux | none (IV via FF set/reset) | −34 LUT, −16 CARRY4 (with block-controller decode) | Low |
| Ping-pong buffer | Input overlaps compression | 1 extra bank (16 words) | 68.1 cycles/block measured on a continuous 64 KiB stream | Medium (ownership): monitors A08, A09, A11, A14 |
| Registered sync reads everywhere | BRAM-compatible, short paths | 1 prefetch cycle (P0) per block | included in the 68-cycle block | Low |

Not implemented (documented future work): overlapping P0–P2 of block n+1
with rounds 62–63 of block n (68 → 65 cycles), 2× round unrolling, carry-save
or 4-2 compressor T1 (Yao 2025), multi-message pipelining.

## 8. Security notes

* **Collision resistance**: SHA-256 has no known practical collision or second
  pre-image attack (generic cost 2^128 / 2^256).
* **Integrity ≠ authenticity**: the checker trusts `ref_digest`. An attacker
  who can replace both the file and the reference passes the check. Protect
  the reference with a signature or an HMAC key in a real system.
* **Length extension**: plain SHA-256 is length-extendable. This does not
  matter for comparing against a trusted digest, but rules out SHA-256(key‖msg)
  as a MAC (use HMAC).
* **Comparator timing**: `~|(digest ^ ref)` is evaluated in one fixed cycle,
  and `done` timing depends only on the file length. There is no early-exit
  timing leak. This is **not** a claim of power/EM side-channel resistance.
* **Fault injection**: a single glitched `match` FF flips the verdict. Hardened
  designs duplicate the comparison and FSM state, or use error-detecting codes.
  Not implemented here.
* Scope: an integrity checker, not a secure-boot system.
