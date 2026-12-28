# Vivado Tcl Console:  cd <path>/mini_gpu   then   source scripts/create_project.tcl
cd [file normalize [file join [file dirname [info script]] ..]]
create_project mini_gpu ./vivado_project -part xc7a100tcsg324-1 -force
add_files -fileset sources_1 [glob ./rtl/*.v]
add_files -fileset sim_1     [glob ./tb/*.v]
add_files -fileset constrs_1 ./constraints/nexys_a7_100t.xdc
set_property top fpga_top [get_filesets sources_1]
set_property top gpu_tb   [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
