
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     basic_synchronous_logic
# Unit Name:       toggle_dff
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export toggle_dff_inc_current_makefile	:= $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export toggle_dff_inc_makefile_directory := $(dir $(toggle_dff_inc_current_makefile))
export toggle_dff_hdl_directory      := $(abspath $(toggle_dff_inc_makefile_directory)/../hdl)
export toggle_dff_hvl_directory      := $(abspath $(toggle_dff_inc_makefile_directory)/../hvl)

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
export toggle_dff_verilog_hdl_files     := \
	$(toggle_dff_hdl_directory)/behavioral_toggle_dff.sv \
	$(toggle_dff_hdl_directory)/structural_toggle_dff.sv \
	$(toggle_dff_hdl_directory)/toggle_flip_flop.sv

export toggle_dff_verilog_hvl_files     :=
	

