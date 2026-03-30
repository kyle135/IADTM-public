
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     Basic Synchronous Logic
#
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export basic_synchronous_logic_inc_current_makefile	:= $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export basic_synchronous_logic_inc_makefile_directory := $(dir $(basic_synchronous_logic_inc_current_makefile))
export basic_synchronous_logic_hdl_directory          := $(abspath $(basic_synchronous_logic_inc_makefile_directory)/../hdl)
export basic_synchronous_logic_hvl_directory          := $(abspath $(basic_synchronous_logic_inc_makefile_directory)/../hvl)
export basic_synchronous_logic_directory              := $(abspath $(basic_synchronous_logic_inc_makefile_directory)/..)

include $(basic_synchronous_logic_directory)/dff/inc/dff_filelist.mk
include $(basic_synchronous_logic_directory)/counters/inc/counters_filelist.mk
include $(basic_synchronous_logic_directory)/edge_detect/inc/edge_detect_filelist.mk
include $(basic_synchronous_logic_directory)/toggle_dff/inc/toggle_dff_filelist.mk

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
export basic_synchronous_logic_verilog_hdl_files     := \
	$(dff_verilog_hdl_files) \
	$(counters_verilog_hdl_files) \
	$(edge_detect_verilog_hdl_files) \
	$(toggle_dff_verilog_hdl_files)

export basic_synchronous_logic_verilog_hvl_files     := \
	$(dff_verilog_hvl_files) \
	$(counters_verilog_hvl_files) \
	$(edge_detect_verilog_hvl_files) \
	$(toggle_dff_verilog_hvl_files)

all_verilog_hdl_files += $(basic_synchronous_logic_verilog_hdl_files)
all_verilog_hvl_files += $(basic_synchronous_logic_verilog_hvl_files)
