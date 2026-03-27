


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
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
MIPS32_1_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

MIPS32_1_TOPS := MIPS32_1
#----------------------------------------------------------------------------------------
# Localism
MIPS32_1_HDL_DIRECTORY := $(abspath $(MIPS32_1_DIRECTORY)/hdl)
MIPS32_1_HVL_DIRECTORY := $(abspath $(MIPS32_1_DIRECTORY)/hvl)
MIPS32_1_INCLUDE := $(abspath $(MIPS32_1_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
include $(IADTM_IP_DIRECTORY)/units/APB/APBMemoryInterface/inc/APBMemoryInterface_filelist.mk
include $(MIPS32_1_DIRECTORY)/ALU/inc/ALU_filelist.mk
include $(MIPS32_1_DIRECTORY)/ProgramCounter/inc/ProgramCounter_filelist.mk
include $(MIPS32_1_DIRECTORY)/Registers/inc/Registers_filelist.mk
include $(MIPS32_1_DIRECTORY)/instruction_decoder/inc/instruction_decoder_filelist.mk
include $(MIPS32_1_DIRECTORY)/DataMemory/inc/DataMemory_filelist.mk
include $(MIPS32_1_DIRECTORY)/InstructionMemory/inc/InstructionMemory_filelist.mk
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
# FIX ME LATER: Add C-Model
ALL_C_FILES = 

# $(MIPS32_1_HVL_DIRECTORY)/CModel/MIPS32_1CModel.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(MIPS32_1_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(MIPS32_1_HDL_DIRECTORY)/MIPS32_1_hdl_pkg.sv \
	$(MIPS32_1_HDL_DIRECTORY)/MIPS32_1.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(MIPS32_1_HVL_DIRECTORY)/MIPS32_1_hvl_pkg.sv \
	$(MIPS32_1_HVL_DIRECTORY)/MIPS32_1_tb.sv
