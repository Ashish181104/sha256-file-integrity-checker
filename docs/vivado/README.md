# Original Vivado screenshots

Unedited screenshots from AMD Vivado.

| File | Content |
|---|---|
| `vivado_rtl_schematic_top.png` | Elaborated RTL schematic of `sha256_file_integrity_top`: 7 cells (`u_mbuf`, `u_core`, `u_blkctl`, `u_pad`, `u_fic`, `u_status`, `u_cmp`), 533 I/O ports, 634 nets |
| `xsim_01_start_and_block1_0-1.6us.png` | `rst`, `start`, bytes streaming, `digest` IV → `fc99a2df…` after block 1 |
| `xsim_02_blocks2-4_tlast_1.5-3.0us.png` | `tready` dip (both buffer halves full), `tlast` on byte `ff`, H after blocks 2–4 |
| `xsim_03_done_match1_2.9-4.5us.png` | one-cycle `done` with `match = 1`, next file (tampered copy) starts |
| `xsim_04_tampered_start_3.8-5.4us.png` | tampered copy streaming in, H restarts at the IV |
| `xsim_05_tampered_done_match0_6.7-8.3us.png` | `done` with `match = 0`, digest differs from `ref_digest` |

Run: system testbench `tb_sha256_file_integrity`, vector set = 256-byte file + copy with byte 100
flipped (`python/generate_test_vectors.py` → `spec_256`, `spec_256_tampered`), 10 ns clock.
The signals below `error` in the wave window (`done_count`, `mem`, `name`, `len`, …) are testbench
variables; `tb/tb_sha256_view.v` gives a view with only the result signals.
