#!/usr/bin/env python3
"""Independent post-simulation checker.

Parses the testbench log lines
    RESULT <name> len=<L> digest=<64 hex> match=<0|1> error=<3 bits>
re-reads vectors/<name>.hex, recomputes SHA-256 with hashlib and checks:
  * the RTL digest equals hashlib's digest of the streamed bytes
  * the RTL match flag equals the expectation in manifest.txt
This does not trust anything the RTL or the testbench computed.

Usage: python3 verify_digest.py sim.log --vectors ../vectors
Exit status 0 = all pass.
"""
import argparse
import hashlib
import os
import re
import sys

RESULT_RE = re.compile(r"RESULT (\S+) len=(\d+) digest=([0-9a-f]{64}) match=([01])")


def load_bytes(path, length):
    vals = [int(x, 16) for x in open(path).read().split()]
    return bytes(vals[:length])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("--vectors", default="vectors")
    a = ap.parse_args()
    manifest = {}
    for line in open(os.path.join(a.vectors, "manifest.txt")):
        name, length, hexf, ref, expect = line.split()
        manifest[name] = (int(length), hexf, ref, int(expect))
    seen, fails = 0, 0
    for line in open(a.log):
        m = RESULT_RE.search(line)
        if not m:
            continue
        name, length, digest, match = m.group(1), int(m.group(2)), m.group(3), int(m.group(4))
        L, hexf, ref, expect = manifest[name]
        data = load_bytes(os.path.join(a.vectors, hexf), L)
        good = hashlib.sha256(data).hexdigest()
        ok = (length == L) and (digest == good) and (match == expect)
        seen += 1
        fails += not ok
        print(f"{'PASS' if ok else 'FAIL'} {name:24s} len={L:5d} digest_ok={digest == good} match={match} expect={expect}")
    missing = set(manifest) - {RESULT_RE.search(l).group(1) for l in open(a.log) if RESULT_RE.search(l)}
    for n in sorted(missing):
        print(f"FAIL {n:24s} no RESULT line in log")
    fails += len(missing)
    print(f"\n{seen} results checked, {fails} failures")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
