#!/usr/bin/env bash
# Open-source regression: Icarus Verilog (strict -g2005) + cocotb + hashlib re-check.
# Usage: ./scripts/run_all_sims.sh      (from the project root)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p sim
python3 python/generate_test_vectors.py --outdir vectors
fail=0
for P in 1 0; do for S in distributed block; do
    iverilog -g2005 -s tb_sha256_file_integrity -o sim/sys.vvp -P tb_sha256_file_integrity.PRECOMPUTE=$P \
        -P tb_sha256_file_integrity.BUF_RAM_STYLE=\"$S\" -P tb_sha256_file_integrity.ROM_STYLE=\"$S\" \
        rtl/*.v tb/sha256_checker_monitors.v tb/tb_sha256_file_integrity.v
    vvp -n sim/sys.vvp > sim/system_P${P}_${S}.log
    grep -q "ALL TESTS PASSED" sim/system_P${P}_${S}.log || fail=1
    python3 python/verify_digest.py sim/system_P${P}_${S}.log --vectors vectors > sim/verify_P${P}_${S}.log || fail=1
    echo "system PRECOMPUTE=$P RAM=$S : $(grep SUMMARY sim/system_P${P}_${S}.log) | $(tail -1 sim/verify_P${P}_${S}.log)"
done; done
for P in 1 0; do
    iverilog -g2005 -s tb_sha256_core -o sim/core.vvp -P tb_sha256_core.PRECOMPUTE=$P rtl/*.v tb/tb_sha256_core.v
    vvp -n sim/core.vvp > sim/core_P$P.log; grep -q "ALL CORE TESTS PASSED" sim/core_P$P.log || fail=1
    echo "core   PRECOMPUTE=$P : $(grep 'CORE SUMMARY' sim/core_P$P.log)"
done
iverilog -g2005 -o sim/pad.vvp rtl/sha256_padding_engine.v tb/tb_sha256_padding.v
vvp -n sim/pad.vvp > sim/padding.log; grep -q "ALL PADDING TESTS PASSED" sim/padding.log || fail=1
echo "padding           : $(grep 'PADDING SUMMARY' sim/padding.log)"
iverilog -g2005 -s tb_sha256_hash_datapath -o sim/datapath.vvp rtl/sha256_constants_rom.v rtl/sha256_message_schedule.v rtl/sha256_round_function.v tb/tb_sha256_hash_datapath.v
vvp -n sim/datapath.vvp > sim/datapath.log; grep -q "ALL DATAPATH TESTS PASSED" sim/datapath.log || fail=1
echo "datapath (3 mods) : $(grep 'DATAPATH SUMMARY' sim/datapath.log)"
iverilog -g2005 -s tb_sha256_error_cases -o sim/err.vvp rtl/*.v tb/tb_sha256_error_cases.v
vvp -n sim/err.vvp > sim/error_cases.log; grep -q "ALL ERROR-CASE TESTS PASSED" sim/error_cases.log || fail=1
echo "error cases       : $(tail -2 sim/error_cases.log | head -1)"
iverilog -g2005 -s tb_sha256_view -o sim/view.vvp rtl/*.v tb/sha256_checker_monitors.v tb/tb_sha256_file_integrity.v tb/tb_sha256_view.v
vvp -n sim/view.vvp > sim/view.log; grep -q "ALL TESTS PASSED" sim/view.log || fail=1
echo "view wrapper      : $(grep -c '^VIEW' sim/view.log) files summarised"
rm -f sim/*.vvp
if command -v cocotb-config >/dev/null; then
    for args in "" "PRECOMPUTE=0" "BUF_RAM_STYLE=block ROM_STYLE=block" "LEN_W=8"; do
        (cd tb/cocotb && rm -rf sim_build results.xml && make $args > ../../sim/cocotb_run.log 2>&1) || fail=1
        echo "cocotb [$args] $(grep -E 'TESTS=' sim/cocotb_run.log | sed 's/  */ /g' | cut -c1-40)"
        grep -q "FAIL=0" sim/cocotb_run.log || fail=1
    done
    rm -rf tb/cocotb/sim_build tb/cocotb/results.xml tb/cocotb/__pycache__
fi
[ $fail -eq 0 ] && echo "REGRESSION PASSED" || { echo "REGRESSION FAILED"; exit 1; }
