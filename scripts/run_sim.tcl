# =============================================================================
# run_sim.tcl - Vivado xsim regression of the Verilog testbenches
# Usage (from the project root, after `python3 python/generate_test_vectors.py --outdir vectors`):
#   vivado -mode batch -source scripts/run_sim.tcl -tclargs [PRECOMPUTE] [BUF_RAM_STYLE]
# =============================================================================
set precompute [expr {[llength $argv] > 0 ? [lindex $argv 0] : 1}]
set style      [expr {[llength $argv] > 1 ? [lindex $argv 1] : "distributed"}]
file mkdir build/xsim
cd build/xsim
set rtl [glob ../../rtl/*.v]
exec xvlog {*}$rtl ../../tb/sha256_checker_monitors.v ../../tb/tb_sha256_file_integrity.v >@stdout
exec xelab tb_sha256_file_integrity -s tb_top \
    -generic_top "PRECOMPUTE=$precompute" \
    -generic_top "BUF_RAM_STYLE=\"$style\"" -generic_top "ROM_STYLE=\"$style\"" \
    -generic_top "VEC_DIR=\"../../vectors\"" >@stdout
exec xsim tb_top -runall -log xsim_system.log >@stdout
puts "Log: build/xsim/xsim_system.log  ->  python3 python/verify_digest.py build/xsim/xsim_system.log --vectors vectors"
