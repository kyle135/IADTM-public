#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for Floating Point registers Module
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
FLOATINGPOINTREGISTERS_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
#----------------------------------------------------------------------------------------
# Localism
FLOATINGPOINTREGISTERS_HDL_DIRECTORY := $(abspath $(FLOATINGPOINTREGISTERS_DIRECTORY)/hdl)
FLOATINGPOINTREGISTERS_HVL_DIRECTORY := $(abspath $(FLOATINGPOINTREGISTERS_DIRECTORY)/hvl)
FLOATINGPOINTREGISTERS_INCLUDE := $(abspath $(FLOATINGPOINTREGISTERS_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
export ALL_VERILOG_HDL_FILES += \
    $(FLOATINGPOINTREGISTERS_HDL_DIRECTORY)/FloatingPointRegisters.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
export ALL_VERILOG_HVL_FILES +=
