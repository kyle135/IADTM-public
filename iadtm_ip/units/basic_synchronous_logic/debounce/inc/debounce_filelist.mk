
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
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
DEBOUNCE_INCLUDE       := $(abspath $(DEBOUNCE_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(DEBOUNCE_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DEBOUNCE_HDL_DIRECTORY)/debounce.sv
