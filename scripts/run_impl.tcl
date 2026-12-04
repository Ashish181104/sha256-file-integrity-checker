# =============================================================================
# run_impl.tcl - opt/place/route (out-of-context) + timing/Fmax extraction
# Usage: vivado -mode batch -source scripts/run_impl.tcl -tclargs <tag> [period_ns]
#        <tag> = build directory name created by run_synth.tcl, e.g. P1_distributed_distributed
# Prints:  WNS, achievable Fmax = 1000/(period - WNS), critical path.
# =============================================================================
set tag    [lindex $argv 0]
set period [expr {[llength $argv] > 1 ? [lindex $argv 1] : 10.0}]
set out    build/$tag
open_checkpoint $out/post_synth.dcp
# override the target period if requested (period sweep)
create_clock -name clk -period $period [get_ports clk]

opt_design
place_design
phys_opt_design
route_design

write_checkpoint -force $out/post_route_${period}ns.dcp
report_utilization                       -file $out/utilization_route.rpt
report_timing_summary -max_paths 10      -file $out/timing_route_${period}ns.rpt
report_timing -max_paths 1 -nworst 1 -path_type full -file $out/critical_path_${period}ns.rpt
report_design_analysis -logic_level_distribution -file $out/logic_levels.rpt

set wns  [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set fmax [expr {1000.0 / ($period - $wns)}]
puts [format "RESULT tag=%s period=%.3f ns WNS=%.3f ns Fmax=%.1f MHz" $tag $period $wns $fmax]
set fh [open $out/fmax.txt a]
puts $fh [format "%s period=%.3f WNS=%.3f Fmax=%.1f" $tag $period $wns $fmax]
close $fh
