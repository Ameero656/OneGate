# Run tools/run_tests.py first to generate the two supplied program vectors.
# vivado -mode batch -source verilog/vivado/simulate.tcl -tclargs <FPGA-part>
if {$argc != 1} {error "usage: simulate.tcl <FPGA-part>"}
set root [file normalize [file join [file dirname [info script]] ../..]]
set out [file join $root build xsim]
file mkdir $out
create_project -force onegate_sim [file join $out project] -part [lindex $argv 0]
add_files [glob [file join $root verilog *.sv]]
set_property top onegate_fpga [get_filesets sources_1]
add_files -fileset sim_1 [file join $root verilog tests trace_tb.sv]
set_property top trace_tb [get_filesets sim_1]
set_property xsim.simulate.runtime all [get_filesets sim_1]
foreach name {test_01 test_02} {
    set folder [file join $root build verification $name]
    set image [file join $folder program.mem]
    set vectors [file join $folder expected.vec]
    if {![file exists $vectors]} {error "Run python tools/run_tests.py first"}
    # XSim receives absolute paths, so project/simulation directory changes are safe.
    set_property -name xsim.simulate.xsim.more_options -value [list -testplusarg "image=$image" -testplusarg "vectors=$vectors"] -objects [get_filesets sim_1]
    launch_simulation -simset sim_1 -mode behavioral
    close_sim
    set log [file join $out project onegate_sim.sim sim_1 behav xsim simulate.log]
    set stream [open $log r]
    set contents [read $stream]
    close $stream
    set saved [open [file join $out ${name}.log] w]
    puts $saved $contents
    close $saved
    if {![string match {*PASS trace:*} $contents] || [string match {*Fatal:*} $contents]} {
        error "XSim did not report a passing trace for $name; see $log"
    }
    puts "PASS XSim $name"
}
close_project
