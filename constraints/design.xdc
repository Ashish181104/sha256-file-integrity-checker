## =============================================================================
## design.xdc - timing constraints for sha256_file_integrity_top
## -----------------------------------------------------------------------------
## The core has ~530 top-level signals (256-bit reference + 256-bit digest), far
## more than the 106 user I/Os of xc7a35tcpg236, so it is synthesised and
## implemented OUT-OF-CONTEXT (as an IP block) - see scripts/run_synth.tcl.
## Only the clock is constrained; I/O delays are not meaningful in OOC mode.
##
## The period is a starting target, not a claim: run scripts/run_impl.tcl and
## read WNS. Achievable Fmax = 1000 / (period_ns - WNS_ns) MHz.
## =============================================================================
create_clock -name clk -period 10.000 [get_ports clk]
set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports clk]
