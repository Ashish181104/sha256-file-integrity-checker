#!/usr/bin/env python3
"""Generate the standard regression vector set used by tb_sha256_file_integrity.v.

Contents of vectors/manifest.txt (one test per line):
    NIST/FIPS examples : empty, "abc", 448-bit and 896-bit two-block messages
    padding boundaries : 0, 1, 55, 56, 63, 64, 100, 119, 120, 127, 128, 256 bytes
    larger             : 1 KiB, 4 KiB-1
    spec case          : 256-byte file (bytes 00..FF) + tampered copy (byte 100)
    random             : N random-length random-content messages (seeded)

Usage: python3 generate_test_vectors.py --outdir ../vectors [--random 20 --seed 1]
"""
import argparse
import hashlib
import os
import random

from file_to_vectors import write_vector

NIST = {
    "nist_empty": b"",
    "nist_abc": b"abc",
    "nist_448": b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
    "nist_896": b"abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmn"
                b"hijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu",
}
KNOWN = {  # published FIPS 180-2 / NIST CAVP example digests (cross-checked below)
    "nist_empty": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
    "nist_abc": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    "nist_448": "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
    "nist_896": "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1",
}
BOUNDARY = [0, 1, 55, 56, 63, 64, 100, 119, 120, 127, 128, 256, 1024, 4095]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--outdir", default="vectors")
    ap.add_argument("--random", type=int, default=20)
    ap.add_argument("--maxlen", type=int, default=700)
    ap.add_argument("--seed", type=int, default=1)
    a = ap.parse_args()
    os.makedirs(a.outdir, exist_ok=True)
    open(os.path.join(a.outdir, "manifest.txt"), "w").close()

    def add(name, data, expect=1, ref=None):
        write_vector(a.outdir, name, data, ref or hashlib.sha256(data).hexdigest(), expect)

    for name, msg in NIST.items():
        assert hashlib.sha256(msg).hexdigest() == KNOWN[name], name
        add(name, msg)
    rng = random.Random(a.seed)
    for n in BOUNDARY:
        add(f"len_{n}", bytes(rng.getrandbits(8) for _ in range(n)))
    spec = bytes(range(256))
    add("spec_256", spec)
    bad = bytearray(spec)
    bad[100] ^= 0x01
    add("spec_256_tampered", bytes(bad), expect=0, ref=hashlib.sha256(spec).hexdigest())
    for i in range(a.random):
        n = rng.randrange(0, a.maxlen)
        add(f"rand_{i}_{n}", bytes(rng.getrandbits(8) for _ in range(n)))
    lines = open(os.path.join(a.outdir, "manifest.txt")).read().splitlines()
    print(f"{len(lines)} vectors written to {a.outdir}/manifest.txt")


if __name__ == "__main__":
    main()
