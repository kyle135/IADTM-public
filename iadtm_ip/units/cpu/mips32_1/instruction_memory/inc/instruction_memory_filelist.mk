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
INSTRUCTION_MEMORY_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

INSTRUCTION_MEMORY_TOPS := instruction_memory
#----------------------------------------------------------------------------------------
# Localism
INSTRUCTION_MEMORY_HDL_DIRECTORY := $(abspath $(INSTRUCTION_MEMORY_DIRECTORY)/hdl)
INSTRUCTION_MEMORY_HVL_DIRECTORY := $(abspath $(INSTRUCTION_MEMORY_DIRECTORY)/hvl)
INSTRUCTION_MEMORY_INCLUDE := $(abspath $(INSTRUCTION_MEMORY_DIRECTORY)/inc)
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
ALL_VERILOG_INCLUDE += $(INSTRUCTION_MEMORY_INCLUDE)
ALL_VERILOG_INCLUDE += \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/config/src \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/sequence_items/src \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/sequence/src \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/monitor/src \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/driver/src \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/agent/src \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/score_board/src \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/environment/src \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(IADTM_IP_DIRECTORY)/units/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv \
	$(INSTRUCTION_MEMORY_HDL_DIRECTORY)/instruction_memory.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/interface/src/instruction_memory_interface.sv \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/instruction_memory_hdl_pkg.sv \
	$(INSTRUCTION_MEMORY_HVL_DIRECTORY)/instruction_memory_tb.sv
