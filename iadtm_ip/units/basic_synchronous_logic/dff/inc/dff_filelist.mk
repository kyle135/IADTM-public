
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
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
DFF_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
DFF_HDL_DIRECTORY  := $(abspath $(DFF_DIRECTORY)/hdl)
DFF_HVL_DIRECTORY  := $(abspath $(DFF_DIRECTORY)/hvl)
DFF_INCLUDE        := $(abspath $(DFF_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(DFF_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DFF_HDL_DIRECTORY)/behavioral_dff.sv \
	$(DFF_HDL_DIRECTORY)/structural_dff.sv \
	$(DFF_HDL_DIRECTORY)/dff.sv

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(DFF_HVL_DIRECTORY)/dff_tb.sv
