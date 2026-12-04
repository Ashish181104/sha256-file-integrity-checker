#!/usr/bin/env python3
"""Mutation testing: inject single-line RTL bugs and confirm the Verilog
regression (system TB + assertion monitors) detects every one of them.

Usage (from the project root, after generating vectors):
    python3 scripts/mutation_test.py
Each mutant is compiled with Icarus (-g2005) into a temp dir; the original
RTL is never modified. Exit status 0 = every mutant was killed.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
MUTANTS = [
    ("M1",  "sha256_message_schedule.v", "{3'b000,  x[31:3]}", "{4'b0000,  x[31:4]}", "sigma0 uses SHR4"),
    ("M2",  "sha256_padding_engine.v", "len, 3'b000}", "3'b000, len}", "length field in bytes"),
    ("M3",  "sha256_round_function.v", "assign e_new = d  + t1;", "assign e_new = d  + t2;", "e' = d + T2"),
    ("M4",  "sha256_final_accumulator.v", "if (init)\n                    hw <= IV[255-32*i -: 32];",
            "if (1'b0)\n                    hw <= IV[255-32*i -: 32];", "IV never loaded"),
    ("M5",  "status_controller.v", "assign done         = (st == T_DONE);",
            "assign done         = (st == T_DONE) | (st == T_CMP);", "done two cycles wide"),
    ("M6",  "digest_comparator.v", "else if (compare)    match <= ~diff;", "else if (compare)    match <= 1'b1;",
            "comparator stuck at 1"),
    ("M7",  "sha256_padding_engine.v", "wire        wr_ok  = wr_ready & ~commit;", "wire        wr_ok  = wr_ready;",
            "no stall after commit"),
    ("M8",  "file_input_controller.v", "assign s_axis_tready = armed & (pe_ready | ~legal);",
            "assign s_axis_tready = (pe_ready | ~legal);", "TREADY while idle"),
    ("M9",  "sha256_round_controller.v", "assign blk_release = (state == S_UPD);",
            "assign blk_release = (state == S_UPD) | (state == S_P2);", "bank released early"),
    ("M10", "sha256_round_controller.v", "S_UPD  : state_nx = blk_avail_next ? S_P0 : S_IDLE;",
            "S_UPD  : state_nx = blk_avail_next ? S_P1 : S_IDLE;", "skips P0 prefetch"),
    ("M11", "digest_comparator.v", "if (rst || ref_load) match <= 1'b0;", "if (rst) match <= 1'b0;",
            "match not cleared at start"),
    ("M12", "sha256_message_schedule.v", "wire [31:0] w_m5  = ring[raddr_m5];", "wire [31:0] w_m5  = ring[raddr_m13];",
            "wrong ring tap"),
]


def run(tmp):
    srcs = sorted(os.path.join(tmp, f) for f in os.listdir(tmp) if f.endswith(".v"))
    tb = [os.path.join(ROOT, "tb", "sha256_checker_monitors.v"), os.path.join(ROOT, "tb", "tb_sha256_file_integrity.v")]
    out = os.path.join(tmp, "sim.vvp")
    subprocess.run(["iverilog", "-g2005", "-s", "tb_sha256_file_integrity", "-o", out, "-P", 'tb_sha256_file_integrity.VEC_DIR="%s"' % os.path.join(ROOT, "vectors")]
                   + srcs + tb, check=True, capture_output=True)
    try:
        r = subprocess.run(["vvp", "-n", out], capture_output=True, text=True, timeout=90)
        log = r.stdout
    except subprocess.TimeoutExpired as e:
        log = (e.stdout or b"").decode(errors="ignore") + "\n<simulation timeout>"
    return log


def main():
    killed = 0
    print(f"{'id':4s} {'mutation':28s} {'killed':7s} evidence")
    for mid, fname, old, new, desc in MUTANTS:
        tmp = tempfile.mkdtemp()
        for f in os.listdir(os.path.join(ROOT, "rtl")):
            shutil.copy(os.path.join(ROOT, "rtl", f), tmp)
        p = os.path.join(tmp, fname)
        s = open(p).read()
        assert s.count(old) == 1, f"{mid}: anchor not found"
        open(p, "w").write(s.replace(old, new))
        log = run(tmp)
        shutil.rmtree(tmp)
        asserts = sorted(set(re.findall(r"ASSERTION FAILED (A\d+)", log)))
        summ = re.search(r"SUMMARY tests=(\d+) pass=(\d+) errors=(\d+)", log)
        timeout = "timeout" in log
        dead = bool(asserts) or timeout or (summ and int(summ.group(3)) > 0) or not summ
        killed += dead
        ev = []
        if summ:
            ev.append(f"pass {summ.group(2)}/{summ.group(1)}")
        if asserts:
            ev.append("monitors " + ",".join(asserts))
        if timeout:
            ev.append("timeout")
        print(f"{mid:4s} {desc:28s} {'YES' if dead else 'NO':7s} {'; '.join(ev)}")
    print(f"\n{killed}/{len(MUTANTS)} mutants killed")
    sys.exit(0 if killed == len(MUTANTS) else 1)


if __name__ == "__main__":
    main()
