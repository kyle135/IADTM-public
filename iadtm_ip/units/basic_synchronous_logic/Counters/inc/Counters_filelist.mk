
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     basic_synchronous_logic
# Unit Name:       counters
#
# Description:     
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export counters_inc_current_makefile   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export counters_inc_makefile_directory := $(dir $(counters_inc_current_makefile))
export counters_hdl_directory          := $(abspath $(counters_inc_makefile_directory)/../hdl)
export counters_hvl_directory          := $(abspath $(counters_inc_makefile_directory)/../hvl)

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
export counters_verilog_hdl_files     := \
	$(counters_hdl_directory)/binary_behavioral_counter.sv \
	$(counters_hdl_directory)/binary_structural_counter.sv \
	$(counters_hdl_directory)/binary_counter.sv \
	$(counters_hdl_directory)/gray_code_counter.sv

export counters_verilog_hvl_files     :=
