
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     basic_synchronous_logic
# Unit Name:       edge_detect
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export edge_detect_inc_current_makefile	  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export edge_detect_inc_makefile_directory  := $(dir $(edge_detect_inc_current_makefile))
export edge_detect_hdl_directory           := $(abspath $(edge_detect_inc_makefile_directory)/../hdl)
export edge_detect_hvl_directory           := $(abspath $(edge_detect_inc_makefile_directory)/../hvl)


export edge_detect_tops                   := \
	edge_detect


#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
export edge_detect_verilog_hdl_files     := \
	$(edge_detect_hdl_directory)/behavioral_negative_edge_detect_dff.sv \
	$(edge_detect_hdl_directory)/behavioral_positive_edge_detect_dff.sv \
	$(edge_detect_hdl_directory)/negative_edge_detect.sv \
	$(edge_detect_hdl_directory)/positive_edge_detect.sv \
	$(edge_detect_hdl_directory)/structural_negative_edge_detect_dff.sv \
	$(edge_detect_hdl_directory)/structural_positive_edit_detect_dff.sv

export edge_detect_verilog_hvl_files     :=
	

