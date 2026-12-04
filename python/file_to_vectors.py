#!/usr/bin/env python3
"""Export a file as RTL simulation vectors.

Writes, into --outdir:
    <name>.hex      one byte per line (2 hex digits), original file order
                    -> $readmemh target for the testbench stream memory
    <name>.ref      64-hex-digit SHA-256 digest from hashlib (trusted reference)
    <name>.pad      FIPS 180-4 padded message, one 32-bit big-endian word per line
and appends one line to <outdir>/manifest.txt:
    <name> <length_bytes> <name>.hex <ref_hex> <expected_match>

With --tamper N a second vector '<name>_tampered' is written: byte N is XORed
with 0x01 but the ORIGINAL reference digest is kept, so the RTL must report
match = 0.

Usage:
    python3 file_to_vectors.py myfile.bin --outdir ../vectors --name myfile --tamper 100
"""
import argparse
import hashlib
import os
import struct

from reference_sha256 import pad


def write_vector(outdir, name, data: bytes, ref_hex: str, expect_match: int):
    hex_name = f"{name}.hex"
    with open(os.path.join(outdir, hex_name), "w") as f:
        # an empty file still gets one dummy line so $readmemh never fails;
        # the length field (0) tells the testbench not to send any byte
        f.write("\n".join(f"{b:02x}" for b in data) if data else "00")
        f.write("\n")
    with open(os.path.join(outdir, f"{name}.ref"), "w") as f:
        f.write(ref_hex + "\n")
    # FIPS-padded message as 32-bit big-endian words (unit tests of the padder/core)
    p = pad(data)
    with open(os.path.join(outdir, f"{name}.pad"), "w") as f:
        f.write("\n".join(f"{w:08x}" for w in struct.unpack(f">{len(p) // 4}I", p)) + "\n")
    with open(os.path.join(outdir, "manifest.txt"), "a") as f:
        f.write(f"{name} {len(data)} {hex_name} {ref_hex} {expect_match}\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("file")
    ap.add_argument("--outdir", default="vectors")
    ap.add_argument("--name", default=None)
    ap.add_argument("--tamper", type=int, default=None, help="byte index to flip in a tampered copy")
    a = ap.parse_args()

    data = open(a.file, "rb").read()          # binary mode: no newline translation
    name = a.name or os.path.splitext(os.path.basename(a.file))[0]
    os.makedirs(a.outdir, exist_ok=True)
    ref = hashlib.sha256(data).hexdigest()
    write_vector(a.outdir, name, data, ref, 1)
    print(f"{name}: {len(data)} bytes, sha256 {ref}")
    if a.tamper is not None:
        if not 0 <= a.tamper < len(data):
            raise SystemExit("--tamper index outside the file")
        bad = bytearray(data)
        bad[a.tamper] ^= 0x01
        write_vector(a.outdir, f"{name}_tampered", bytes(bad), ref, 0)
        print(f"{name}_tampered: byte {a.tamper} flipped, original reference kept (expect mismatch)")


if __name__ == "__main__":
    main()
