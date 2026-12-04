#!/usr/bin/env bash
# Word-level logic depth of the round function (baseline vs precompute):
# longest chain of word operators ($xor/$add/...) between registers, measured
# by Yosys 'ltp' on the coarse (pre-techmap) netlist. Structural metric only.
set -euo pipefail
cd "$(dirname "$0")/../synth/yosys/reports"
for P in 0 1; do
  yosys -q -p "read_verilog ../../../rtl/sha256_round_function.v; chparam -set PRECOMPUTE $P sha256_round_function; synth -top sha256_round_function -run :coarse; opt -full; tee -q -o rf_P$P.txt stat; tee -o rf_ltp_P$P.txt ltp" >/dev/null
  echo "PRECOMPUTE=$P: $(grep 'Longest' rf_ltp_P$P.txt)"
done
