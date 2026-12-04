#!/usr/bin/env bash
# Open-source synthesis (Yosys synth_xilinx, xc7) of all four configurations.
# Evidence of primitive inference only (no timing). Reports: synth/yosys/reports/
set -euo pipefail
cd "$(dirname "$0")/../synth/yosys"
mkdir -p reports
for cfg in "1 distributed distributed pre_dist" "0 distributed distributed base_dist" \
           "1 block block pre_block" "0 block block base_block"; do
    set -- $cfg
    sed -e "s/@P@/$1/;s/@B@/$2/;s/@R@/$3/;s/@OUT@/$4/" synth_xc7.ys.tmpl > $4.ys
    yosys -q -l reports/$4.log $4.ys > /dev/null
    grep -hE "mapping memory|forced mapping" reports/$4.log | sort -u > reports/$4.inference.txt
    rm -f $4.ys reports/$4.log
    echo "$4: $(grep -E '^\s+(LUT[1-6]|FDRE|FDSE|CARRY4|RAM32M|RAMB18E1)\s' reports/$4.stat.txt | awk '{printf "%s=%s ",$1,$2}')"
done
