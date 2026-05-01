
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     Basic Synchronous Logic
# Unit Name:       dff
#
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export dff_inc_current_makefile	  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export dff_inc_makefile_directory := $(dir $(dff_inc_current_makefile))
export dff_hdl_directory      := $(abspath $(dff_inc_makefile_directory)/../hdl)
export dff_hvl_directory      := $(abspath $(dff_inc_makefile_directory)/../hvl)

	dff

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
export dff_verilog_hdl_files     := \
	$(dff_hdl_directory)/behavioral_dff.sv \
	$(dff_hdl_directory)/structural_dff.sv \
	$(dff_hdl_directory)/dff.sv


export dff_verilog_hvl_files     :=



