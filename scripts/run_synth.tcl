# =============================================================================
# run_synth.tcl - Vivado synthesis
# Usage (from the project root):
#   vivado -mode batch -source scripts/run_synth.tcl \
#          -tclargs <PRECOMPUTE 0|1> <BUF_RAM_STYLE distributed|block> <ROM_STYLE distributed|block> \
#                   [part]      (default xc7a35tcpg236-1, e.g. xc7k70tfbv676-1)
#   Always out-of-context: the top has 533 ports, more than any package has pins.
# Outputs: build/<tag>/post_synth.dcp, utilization, RAM/ROM inference, timing.
# =============================================================================
set precompute [expr {[llength $argv] > 0 ? [lindex $argv 0] : 1}]
set buf_style  [expr {[llength $argv] > 1 ? [lindex $argv 1] : "distributed"}]
set rom_style  [expr {[llength $argv] > 2 ? [lindex $argv 2] : "distributed"}]
set part       [expr {[llength $argv] > 3 ? [lindex $argv 3] : "xc7a35tcpg236-1"}]
set tag        "P${precompute}_${buf_style}_${rom_style}"
set out        build/$tag
file mkdir $out

read_verilog [glob rtl/*.v]
read_xdc constraints/design.xdc

synth_design -top sha256_file_integrity_top -part $part -mode out_of_context \
    -generic PRECOMPUTE=$precompute \
    -generic BUF_RAM_STYLE=\"$buf_style\" \
    -generic ROM_STYLE=\"$rom_style\" \
    -flatten_hierarchy rebuilt

write_checkpoint -force $out/post_synth.dcp
report_utilization                -file $out/utilization_synth.rpt
report_utilization -hierarchical  -file $out/utilization_hier_synth.rpt
report_ram_utilization            -file $out/ram_utilization.rpt
report_timing_summary -max_paths 10 -file $out/timing_synth.rpt
report_methodology                -file $out/methodology_synth.rpt
# latches must be zero
set latches [get_cells -hier -filter {PRIMITIVE_TYPE =~ REGISTER.LATCH.*}]
puts "INFO: latches inferred = [llength $latches]"
puts "INFO: reports written to $out"
