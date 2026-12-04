#!/usr/bin/env bash
# Re-create the waveform dumps in waveforms/ with the ORIGINAL system testbench
# (tb/tb_sha256_file_integrity.v, BUBBLE_PCT=0 so the timing is easy to read),
# then re-plot the figures in docs/images/.
#   waveforms/abc.vcd                 : "abc" (FIPS 180-4 example), 1 block
#   waveforms/spec_256.vcd            : 256-byte file (bytes 00..ff) + copy with byte 100 flipped
#   waveforms/hello.vcd               : examples/hello.txt + copy with byte 2 flipped
# Open any .vcd with GTKWave (gtkwave waveforms/hello.vcd).
# Usage: ./scripts/make_waveforms.sh      (from the project root)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build waveforms
python3 python/generate_test_vectors.py --outdir vectors > /dev/null

run() {   # $1 = name, $2 = vector folder
    iverilog -g2005 -s tb_sha256_file_integrity -o build/wave.vvp \
        -P tb_sha256_file_integrity.BUBBLE_PCT=0 -P "tb_sha256_file_integrity.VEC_DIR=\"$2\"" \
        rtl/*.v tb/sha256_checker_monitors.v tb/tb_sha256_file_integrity.v
    (cd build && vvp -n wave.vvp +vcd > "../waveforms/$1.log")
    mv build/tb_sha256_file_integrity.vcd "waveforms/$1.vcd"
    grep -E "RESULT|PASSED|FAILED" "waveforms/$1.log"
}

rm -rf build/w_abc build/w_spec build/w_hello
mkdir -p build/w_abc build/w_spec
grep '^nist_abc ' vectors/manifest.txt > build/w_abc/manifest.txt;  cp vectors/nist_abc.* build/w_abc/
grep -E '^spec_256(_tampered)? ' vectors/manifest.txt > build/w_spec/manifest.txt; cp vectors/spec_256* build/w_spec/
python3 python/file_to_vectors.py examples/hello.txt --outdir build/w_hello --name hello --tamper 2 > /dev/null

run abc      "$PWD/build/w_abc"
run spec_256 "$PWD/build/w_spec"
run hello    "$PWD/build/w_hello"
rm -f build/wave.vvp

python3 scripts/plot_figures.py
