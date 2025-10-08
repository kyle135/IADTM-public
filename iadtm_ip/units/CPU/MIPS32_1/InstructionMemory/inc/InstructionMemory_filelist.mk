#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
INSTRUCTIONMEMORY_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

INSTRUCTIONMEMORY_TOPS := INSTRUCTIONMEMORY
#----------------------------------------------------------------------------------------
# Localism
INSTRUCTIONMEMORY_HDL_DIRECTORY := $(abspath $(INSTRUCTIONMEMORY_DIRECTORY)/hdl)
INSTRUCTIONMEMORY_HVL_DIRECTORY := $(abspath $(INSTRUCTIONMEMORY_DIRECTORY)/hvl)
INSTRUCTIONMEMORY_INCLUDE := $(abspath $(INSTRUCTIONMEMORY_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE +=
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(INSTRUCTIONMEMORY_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(IADTM_IP_DIRECTORY)/units/CPU/MIPS32_1/hdl/MIPS32_1_hdl_pkg.sv \
	$(INSTRUCTIONMEMORY_HDL_DIRECTORY)/InstructionMemory.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES +=
