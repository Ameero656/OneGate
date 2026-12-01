# vivado -mode batch -source verilog/vivado/build.tcl -tclargs <part> ?period-ns? ?synth|route?
# Board-independent out-of-context build; no board pins or bitstream are implied.
if {$argc < 1 || $argc > 3} {
    error "usage: build.tcl <FPGA-part> ?clock-period-ns=10? ?synth|route=route?"
}
set part [lindex $argv 0]
set period [expr {$argc >= 2 ? [lindex $argv 1] : 10.0}]
set mode [expr {$argc >= 3 ? [lindex $argv 2] : "route"}]
if {![string is double -strict $period] || $period <= 0} {error "Clock period must be positive"}
if {$mode ni {synth route}} {error "Build mode must be synth or route"}
if {[llength [get_parts -quiet $part]] != 1} {error "FPGA part is not installed: $part"}
set root [file normalize [file join [file dirname [info script]] ../..]]
set out [file join $root build vivado $part ${period}ns]
file mkdir $out
set status [open [file join $out status.txt] w]
puts $status "Build in progress; no passing timing result yet."
close $status
create_project -force onegate [file join $out project] -part $part
set_property target_language Verilog [current_project]
add_files [glob [file join $root verilog *.sv]]
set_property top onegate_fpga [current_fileset]
set xdc [open [file join $out clock.xdc] w]
puts $xdc "create_clock -name cpu_clk -period $period \[get_ports clk\]"
# Provisional synchronous-host budgets for OOC analysis, not board constraints.
puts $xdc "set_input_delay [expr {$period * 0.2}] -clock cpu_clk \[get_ports {reset program_write program_address* program_data*}\]"
puts $xdc "set_output_delay [expr {$period * 0.2}] -clock cpu_clk \[all_outputs\]"
close $xdc
add_files -fileset constrs_1 [file join $out clock.xdc]
update_compile_order -fileset sources_1
synth_design -top onegate_fpga -part $part -mode out_of_context
report_utilization -file [file join $out synth_utilization.rpt]
report_drc -file [file join $out synth_drc.rpt]
write_checkpoint -force [file join $out synthesized.dcp]
write_verilog -force -mode funcsim [file join $out synthesized.v]
if {$mode eq "route"} {
    opt_design
    place_design
    route_design
    report_utilization -file [file join $out routed_utilization.rpt]
    report_timing_summary -report_unconstrained -file [file join $out timing_summary.rpt]
    report_timing -delay_type max -max_paths 10 -file [file join $out setup_paths.rpt]
    report_timing -delay_type min -max_paths 10 -file [file join $out hold_paths.rpt]
    check_timing -verbose -file [file join $out check_timing.rpt]
    report_drc -file [file join $out routed_drc.rpt]
    write_checkpoint -force [file join $out routed.dcp]
    set setup [get_timing_paths -delay_type max -max_paths 1]
    set hold [get_timing_paths -delay_type min -max_paths 1]
    if {![llength $setup] || ![llength $hold]} {error "Missing setup/hold timing paths"}
    set setup_slack [get_property SLACK $setup]
    set hold_slack [get_property SLACK $hold]
    set status [open [file join $out status.txt] w]
    puts $status "Routed OOC design: part=$part period=${period}ns setup_slack=${setup_slack}ns hold_slack=${hold_slack}ns"
    puts $status "This is not a board implementation or ASIC signoff."
    close $status
    if {$setup_slack < 0 || $hold_slack < 0} {error "Design missed requested setup/hold timing; inspect reports"}
} else {
    set status [open [file join $out status.txt] w]
    puts $status "Synthesis completed. Routing and timing remain unverified."
    close $status
}
puts "BUILD COMPLETE: $out"
close_project
