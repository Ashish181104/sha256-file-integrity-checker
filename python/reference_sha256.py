#!/usr/bin/env python3
"""Pure-Python FIPS 180-4 SHA-256 model with debug traces.

The *independent* reference for verification is always Python's hashlib;
this model exists to print intermediate values (padded blocks, W[t], a..h per
round, H after each block) so an RTL mismatch can be localised quickly.
It is self-checked against hashlib every time it is used.

Usage:
    python3 reference_sha256.py "abc"                # text message
    python3 reference_sha256.py --file data.bin      # file
    python3 reference_sha256.py --file data.bin --trace-rounds 0,1,63
"""
import argparse
import hashlib
import struct

K = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
]
IV = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
MASK = 0xFFFFFFFF


def rotr(x, n):
    return ((x >> n) | (x << (32 - n))) & MASK


def pad(msg: bytes) -> bytes:
    """FIPS 180-4 sec. 5.1.1: 0x80, k zero bytes, 64-bit big-endian bit length."""
    k = (55 - len(msg)) % 64
    return msg + b"\x80" + b"\x00" * k + struct.pack(">Q", 8 * len(msg))


def sha256_trace(msg: bytes, trace_rounds=()):
    """Return (hex digest, list of per-block traces)."""
    H = IV[:]
    p = pad(msg)
    traces = []
    for blk in range(len(p) // 64):
        W = list(struct.unpack(">16I", p[64 * blk:64 * blk + 64]))
        for t in range(16, 64):
            s0 = rotr(W[t - 15], 7) ^ rotr(W[t - 15], 18) ^ (W[t - 15] >> 3)
            s1 = rotr(W[t - 2], 17) ^ rotr(W[t - 2], 19) ^ (W[t - 2] >> 10)
            W.append((s1 + W[t - 7] + s0 + W[t - 16]) & MASK)
        a, b, c, d, e, f, g, h = H
        rounds = {}
        for t in range(64):
            S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
            ch = (e & f) ^ (~e & g)
            T1 = (h + S1 + ch + K[t] + W[t]) & MASK
            S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
            mj = (a & b) ^ (a & c) ^ (b & c)
            T2 = (S0 + mj) & MASK
            h, g, f, e, d, c, b, a = g, f, e, (d + T1) & MASK, c, b, a, (T1 + T2) & MASK
            if t in trace_rounds:
                rounds[t] = (W[t], a, b, c, d, e, f, g, h)
        H = [(x + y) & MASK for x, y in zip(H, (a, b, c, d, e, f, g, h))]
        traces.append({"block": blk, "W": W, "rounds": rounds, "H": H[:]})
    digest = "".join(f"{x:08x}" for x in H)
    if digest != hashlib.sha256(msg).hexdigest():
        raise AssertionError("reference model disagrees with hashlib")
    return digest, traces


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("text", nargs="?", default=None)
    ap.add_argument("--file")
    ap.add_argument("--trace-rounds", default="")
    a = ap.parse_args()
    msg = open(a.file, "rb").read() if a.file else (a.text or "").encode()
    tr = tuple(int(x) for x in a.trace_rounds.split(",") if x)
    digest, traces = sha256_trace(msg, tr)
    print(f"length   : {len(msg)} bytes, {len(pad(msg)) // 64} block(s)")
    for blk in traces:
        print(f"block {blk['block']}: W0..3 = " + " ".join(f"{w:08x}" for w in blk["W"][:4]))
        for t, v in sorted(blk["rounds"].items()):
            print(f"  t={t:2d} W={v[0]:08x} " + " ".join(f"{x:08x}" for x in v[1:]))
        print("  H = " + " ".join(f"{x:08x}" for x in blk["H"]))
    print(f"digest   : {digest}  (matches hashlib)")


if __name__ == "__main__":
    main()
