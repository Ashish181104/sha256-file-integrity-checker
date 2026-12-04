#!/usr/bin/env python3
"""Static audit of the RTL / testbenches (Phase 9 checklist, automated part).

Checks:
  1. SHA-256 constants in RTL == FIPS values (K from cube roots, IV from square
     roots of primes, recomputed here with high-precision arithmetic).
  2. No SystemVerilog constructs anywhere (project is Verilog-2005 + Python).
  3. RTL hygiene: `default_nettype none, no '#' delays, no $display/$finish,
     'initial' only for ROM contents.
  4. Verilator -Wall lint (Verilog-2005 mode) is clean, if verilator exists.
     (-Wall includes BLKSEQ: a blocking '=' in a clocked block fails this check.)
  5. Yosys finds no latches / combinational loops ('check -assert'), if yosys exists.
Exit status 0 = all checks pass.
"""
import glob
import os
import re
import shutil
import subprocess
import sys
from decimal import Decimal, getcontext

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RTL = sorted(glob.glob(os.path.join(ROOT, "rtl", "*.v")))
TB = sorted(glob.glob(os.path.join(ROOT, "tb", "*.v")))
fails = []


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        fails.append(msg)


def primes(n):
    out, k = [], 2
    while len(out) < n:
        if all(k % p for p in out):
            out.append(k)
        k += 1
    return out


# 1. constants ------------------------------------------------------------------
getcontext().prec = 60
P = primes(64)
K = [int((Decimal(p) ** (Decimal(1) / 3) % 1) * 2 ** 32) for p in P]
IV = [int((Decimal(p).sqrt() % 1) * 2 ** 32) for p in P[:8]]
rom = open(os.path.join(ROOT, "rtl", "sha256_constants_rom.v")).read()
rtl_k = {}
for idx, val in re.findall(r"6'd(\d+)\s*:\s*k_const\s*=\s*32'h([0-9a-f]{8})", rom):
    rtl_k[int(idx)] = int(val, 16)
rtl_k[63] = int(re.search(r"default:\s*k_const\s*=\s*32'h([0-9a-f]{8})", rom).group(1), 16)
check(len(rtl_k) == 64 and all(rtl_k[i] == K[i] for i in range(64)),
      "all 64 round constants K match cube roots of the first 64 primes")
acc = open(os.path.join(ROOT, "rtl", "sha256_final_accumulator.v")).read()
iv_rtl = [int(x, 16) for x in re.findall(r"32'h([0-9a-f]{8})", acc)]
check(iv_rtl == IV, "initial hash value H(0) matches square roots of the first 8 primes")

# 2. no SystemVerilog -------------------------------------------------------------
SV = r"\b(logic|always_ff|always_comb|always_latch|bit|interface|modport|typedef|enum|struct|" \
     r"assert|assume|property|sequence|covergroup|program|import|package|unique|priority|bind|" \
     r"int|byte|shortint|longint|string|class|final)\b"
files = RTL + TB
sv_hits = []
for f in files:
    code = re.sub(r"//.*|/\*.*?\*/", "", open(f).read(), flags=re.S)
    code = re.sub(r'"[^"\n]*"', '""', code)
    for m in re.finditer(SV, code):
        sv_hits.append(f"{os.path.basename(f)}: {m.group(0)}")
check(not sv_hits, "no SystemVerilog keywords in rtl/ or tb/" + (f" -> {sv_hits[:5]}" if sv_hits else ""))
check(not glob.glob(os.path.join(ROOT, "**", "*.sv"), recursive=True), "no .sv files in the project")

# 3. RTL hygiene ------------------------------------------------------------------
for f in RTL:
    n = os.path.basename(f)
    raw = open(f).read()
    code = re.sub(r"//.*|/\*.*?\*/", "", raw, flags=re.S)
    check("`default_nettype none" in raw, f"{n}: `default_nettype none")
    check(not re.search(r"#\s*\d", code.replace("#(", "")), f"{n}: no # delays")
    check(not re.search(r"\$(display|finish|stop|write|readmem)", code), f"{n}: no simulation system tasks")
    if "initial" in code:
        check(n == "sha256_constants_rom.v", f"{n}: 'initial' used only for ROM contents")

# 4. Verilator lint --------------------------------------------------------------
if shutil.which("verilator"):
    r = subprocess.run(["verilator", "--lint-only", "-Wall", "-Wno-DECLFILENAME",
                        "--default-language", "1364-2005", "--top-module", "sha256_file_integrity_top"] + RTL,
                       capture_output=True, text=True)
    check(r.returncode == 0 and "Warning" not in r.stderr, "verilator -Wall (Verilog-2005) lint clean, incl. BLKSEQ/latch/width checks")
else:
    print("SKIP verilator not installed")

# 5. Yosys structural checks -------------------------------------------------------
if shutil.which("yosys"):
    r = subprocess.run(["yosys", "-q", "-p",
                        "read_verilog " + " ".join(RTL) + "; synth -top sha256_file_integrity_top -flatten; "
                        "select -assert-none t:$dlatch t:$adlatch t:$sr t:$dlatchsr; check -assert"],
                       capture_output=True, text=True)
    check(r.returncode == 0, "yosys: no latches, no combinational loops, no multiple drivers")
else:
    print("SKIP yosys not installed")

print(f"\naudit: {len(fails)} failure(s)")
sys.exit(1 if fails else 0)
