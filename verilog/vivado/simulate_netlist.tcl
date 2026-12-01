# vivado -mode batch -source verilog/vivado/simulate_netlist.tcl -tclargs <part> <synthesized.v>
if {$argc != 2} {error "usage: simulate_netlist.tcl <FPGA-part> <synthesized.v>"}
set root [file normalize [file join [file dirname [info script]] ../..]]
set netlist [file normalize [lindex $argv 1]]
if {![file exists $netlist]} {error "Synthesized netlist not found: $netlist"}
set out [file join $root build netlist_sim]
file mkdir $out
create_project -force onegate_gates [file join $out project] -part [lindex $argv 0]
add_files $netlist
set_property top onegate_fpga [get_filesets sources_1]
add_files -fileset sim_1 [file join $root verilog tests trace_tb.sv]
set_property top trace_tb [get_filesets sim_1]
set_property verilog_define {GATE_LEVEL} [get_filesets sim_1]
set_property xsim.simulate.runtime all [get_filesets sim_1]
foreach name {test_01 test_02 add8_01 windows_15 random_02} {
    set folder [file join $root build verification $name]
    set image [file join $folder program.mem]
    set vectors [file join $folder expected.vec]
    if {![file exists $vectors]} {error "Run python tools/run_tests.py first"}
    set_property -name xsim.simulate.xsim.more_options -value [list -testplusarg "image=$image" -testplusarg "vectors=$vectors"] -objects [get_filesets sim_1]
    launch_simulation -simset sim_1 -mode behavioral
    close_sim
    set log [file join $out project onegate_gates.sim sim_1 behav xsim simulate.log]
    set stream [open $log r]
    set contents [read $stream]
    close $stream
    set saved [open [file join $out ${name}.log] w]
    puts $saved $contents
    close $saved
    if {![string match {*PASS trace:*} $contents] || [string match {*Fatal:*} $contents]} {
        error "Netlist simulation did not pass for $name; see $log"
    }
    puts "PASS synthesized netlist $name"
}
close_project
