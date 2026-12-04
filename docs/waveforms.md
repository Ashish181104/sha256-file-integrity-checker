# Waveforms: what to look at

All waveforms are the original AMD Vivado xsim screenshots in [`docs/vivado/`](vivado/)
(system testbench, 256-byte file `00..ff` followed by the same file with byte 100 flipped).

## Signal map

| Signal (under `dut`) | Module | Meaning |
|---|---|---|
| `start` | top input | one-cycle pulse, accepted only when idle |
| `s_axis_tvalid/tready/tdata/tlast` | file_input_controller | a byte moves when `tvalid = tready = 1` |
| `u_pad.st` | padding engine | 0 IDLE, 1 DATA, 2 PAD80, 3 ZERO, 4 LEN |
| `u_pad.pos`, `u_pad.ebyte` | padding engine | byte position 0..63 and the byte emitted |
| `u_pad.buf_we`, `buf_word`, `buf_wdata` | padding engine | word write, one cycle after its 4th byte |
| `u_pad.commit` | padding engine | block complete (after byte 63) |
| `u_blkctl.full` | block controller | one bit per buffer half (`11` = both full → `tready = 0`) |
| `u_core.u_ctrl.state`, `t` | round controller | 0 IDLE, 1 P0, 2 P1, 3 P2, 4 RND, 5 UPD; round number |
| `u_core.k_q`, `u_core.w0` | ROM, schedule | K[t] and W[t] |
| `u_core.a … h`, `u_core.p` | compression state | working variables, p = h + K + W |
| `digest` | final accumulator | IV at start, H + a..h after every block |
| `u_status.st` | status controller | 0 IDLE, 1 BUSY, 2 CMP, 3 DONE |
| `done`, `match`, `busy`, `error` | outputs | result |

## Screenshots

| Screenshot | Shows |
|---|---|
| `xsim_01_start_and_block1_0-1.6us.png` | `start`, bytes streaming, `digest` IV `6a09e667…` → `fc99a2df…` after block 1 |
| `xsim_02_blocks2-4_tlast_1.5-3.0us.png` | `tready` dip (both buffer halves full), `tlast` on byte `ff`, H after blocks 2–4 |
| `xsim_03_done_match1_2.9-4.5us.png` | one-cycle `done` with **`match = 1`** (digest `40aff2e9…` = `ref_digest`) |
| `xsim_04_tampered_start_3.8-5.4us.png` | tampered copy starts, H restarts at the IV |
| `xsim_05_tampered_done_match0_6.7-8.3us.png` | `done` with **`match = 0`** (digest differs from `ref_digest`) |

The H chain of the original file is `6a09e667` → `fc99a2df` → `593253ad` → `2bed68b9` → `b3faf2c3` → `40aff2e9`;
the tampered copy equals it after block 1 and diverges from block 2 (byte 100 lies in block 2).

To see internal signals, add them in the Scope/Objects panel (e.g. `dut/u_pad/st`,
`dut/u_core/u_ctrl/state`, `dut/u_core/a`) and `restart`, `run all`, or set `tb/tb_sha256_view.v`
as top for a view with only the result signals.

## Timing landmarks (256-byte file, 10 ns clock, no input gaps)

| Time | Event |
|---|---|
| 55 ns | `start` |
| ~705 ns | 1-cycle `tready` dip: hand-over to the second buffer half |
| 1355–1405 ns | `tready` low: both halves full, waiting for the core |
| 2715 ns | `tlast` on byte `ff` |
| 4135 ns | `done`, `match = 1`, digest `40aff2e9…` (409 cycles) |
| 8255 ns | tampered copy: `done`, `match = 0`, digest `a9bf232c…` |
