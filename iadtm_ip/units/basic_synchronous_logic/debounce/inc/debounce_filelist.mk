
#---------------------------------------------------------------------------------------
# Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#                  SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     basic_synchronous_logic
# Unit Name:       debounce
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE       := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY     := $(dir $(CURRENT_MAKEFILE))
DEBOUNCE_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
DEBOUNCE_HDL_DIRECTORY := $(abspath $(DEBOUNCE_DIRECTORY)/hdl)
DEBOUNCE_HVL_DIRECTORY := $(abspath $(DEBOUNCE_DIRECTORY)/hvl)
DEBOUNCE_INCLUDE       := $(abspath $(DEBOUNCE_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(DEBOUNCE_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DEBOUNCE_HDL_DIRECTORY)/debounce.sv

ALL_VERILOG_HVL_FILES += \
	$(DEBOUNCE_HVL_DIRECTORY)/debounce_tb.sv
