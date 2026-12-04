# Checking any file, with a tampered copy

Worked example with `examples/hello.txt` (the 11 bytes `hello world`, no newline).
All outputs below are from a real run.

## 1. Convert the file

```bash
python3 python/file_to_vectors.py examples/hello.txt --outdir vectors --name hello --tamper 2
```

```
hello: 11 bytes, sha256 b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9
hello_tampered: byte 2 flipped, original reference kept (expect mismatch)
```

| Argument | Meaning |
|---|---|
| `examples/hello.txt` | any file, any type (read in binary mode) |
| `--outdir vectors` | folder the testbench reads (`VEC_DIR`) |
| `--name hello` | test name, no spaces |
| `--tamper 2` | also write a copy with byte 2 XOR `0x01`, keeping the **original** reference digest (must be smaller than the file size) |

## 2. Files created

| File | Content |
|---|---|
| `hello.hex` | the bytes, one per line: `68 65 6c 6c 6f 20 77 6f 72 6c 64` |
| `hello_tampered.hex` | `68 65 6d 6c 6f 20 77 6f 72 6c 64` = "hemlo world" (`6c` XOR `01` = `6d`) |
| `hello.ref` | reference digest from Python `hashlib` |
| `*.pad` | FIPS-padded 32-bit words (used by the unit testbenches) |
| `manifest.txt` | one line per test: `name length hexfile reference_digest expected_match` |

```
hello          11 hello.hex          b94d27b9…cde9 1
hello_tampered 11 hello_tampered.hex b94d27b9…cde9 0
```

Both lines carry the same original reference; the tampered copy must therefore fail.

## 3. Simulate

Run the system testbench with `VEC_DIR` pointing at the folder (Vivado: see
[getting_started.md](getting_started.md); Linux: `iverilog … && vvp`):

```
RESULT hello          len=11 digest=b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9 match=1 error=000 cycles=136
RESULT hello_tampered len=11 digest=184db51a3592a74c24a1ffbffe5368ade313ae32a82053065314f9526b48f2ca match=0 error=000 cycles=136
ALL TESTS PASSED
```

| File | Hardware digest | Equal to reference? | `match` |
|---|---|---|---|
| hello world | `b94d27b9…` | yes | **1**: file unchanged |
| hemlo world | `184db51a…` | no | **0**: modification detected |

One flipped bit changes the whole 256-bit digest (avalanche effect).

## 4. Independent check

```powershell
Get-FileHash examples\hello.txt -Algorithm SHA256      # Windows
```
```bash
sha256sum examples/hello.txt                           # Linux
```

Both print `b94d27b9…cde9`, the same digest as the hardware.

## 5. Checking against a digest you were given

If you received a file together with its expected SHA-256, replace the 4th column of its line in
`manifest.txt` with that digest (64 lowercase hex characters). `match = 1` then means the file
equals the one the digest was made from; `match = 0` means it differs (or the digest is wrong).

## Notes

* Large files: set the testbench parameter `MAXLEN` ≥ file size in bytes (default 8192). This
  limits only the testbench memory; the hardware itself accepts up to 2³² − 1 bytes.
* Simulation time grows with the file: about 68 cycles per 64 bytes.
