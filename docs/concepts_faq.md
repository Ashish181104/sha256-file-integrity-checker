# Concepts and FAQ

Short answers to the questions most often asked about this design.

### Why is padding needed?
SHA-256 processes whole 512-bit (64-byte) blocks. Padding fills the last block:
`file bytes | 0x80 | 0x00 … | 64-bit length in bits`.

### Why `0x80`?
FIPS 180-4 appends a single `1` bit after the message. For byte-aligned files that bit plus seven
zeros is the byte `1000 0000` = `0x80`. It marks where the file ends, so `61 62 63` ("abc") and
`61 62 63 00` cannot pad to the same data.

### Why add the length?
It makes messages of different lengths always pad differently (Merkle–Damgård strengthening),
which is part of SHA-256's collision resistance.

### Is the stored length in bits or bytes?
The counter `len` counts **bytes** (+1 per accepted byte). The last 8 bytes of the final block hold
the length in **bits**, `8·len`, computed as `{len, 3'b000}` (a left shift by 3, no multiplier).
For `hello.txt`: `len = 11`, stored value `88 = 0x58` → `00 00 00 00 00 00 00 58`.

### How many zero bytes and blocks?
`k = (55 − L) mod 64` zero bytes, `N = ⌊(L + 8)/64⌋ + 1` blocks.
L = 11 → k = 44, N = 1. L = 55 → k = 0, N = 1. L = 56 → k = 63, N = 2.

### How does it accept any file size?
Bytes stream in one per clock and only two blocks are buffered; `tlast` marks the end; the padding
engine adds the extra block itself when needed; H0..H7 chain the blocks. The same hardware handles
0 bytes up to 2³² − 1 bytes (`LEN_W = 32`; up to 2⁶⁰ − 1 with `LEN_W = 60`).

### Why 68 cycles per block?
P0, P1, P2 (3 cycles: the buffer and K ROM return data one cycle after the address) + 64 rounds
(one per clock) + UPD (1 cycle: H ← H + a..h) = 68.

### Why 64 rounds, not more?
Each round creates only two new words (a and e), so many rounds are needed to spread every input
bit over all 256 state bits. 64 rounds leave a large safety margin: published attacks only reach
reduced-round versions (practical collisions on 31 steps, ASIACRYPT 2024; semi-free-start on 39).
More rounds would cost time without a practical security gain. 64 also matches the 64 constants
K[t] and the 64 schedule words W[t].

### What do the IV and K constants mean?
IV (H0..H7) = first 32 bits of the fractional parts of the square roots of the first 8 primes
(√2 → `6a09e667`). K[0..63] = the same for the cube roots of the first 64 primes (∛2 → `428a2f98`).
Fixed by the standard, identical for every file.

### Why does `match` look like 0 in a zoomed-out waveform?
`match` becomes 1 at `done` and is cleared at the next `start`, a few cycles later, so that a new
file can never show an old result. Zoom in at `done`, or use `result_match` / `match_history` in
`tb/tb_sha256_view.v`.

### Why does Vivado fail in placement?
The top level has 533 ports. Run synthesis/implementation out-of-context (see
`scripts/run_synth.tcl`); utilisation and timing are still real.

### Can it store passwords?
SHA-256 is a building block (inside PBKDF2 / HMAC), but plain fast SHA-256 should not store
passwords: fast hashing helps brute force. Password storage uses salted slow schemes
(bcrypt, scrypt, Argon2, PBKDF2). This design targets file and firmware integrity.

### Integrity vs authenticity
A matching digest proves the file is unchanged relative to the reference. It does not prove who
created the reference; for that use HMAC or a digital signature.
