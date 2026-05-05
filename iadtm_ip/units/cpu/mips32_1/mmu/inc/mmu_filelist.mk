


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
MMU_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
MIPS32_1_DIRECTORY := $(abspath $(MMU_DIRECTORY)/..)

MMU_TOPS := mmu
#----------------------------------------------------------------------------------------
# Localism
MMU_HDL_DIRECTORY := $(abspath $(MMU_DIRECTORY)/hdl)
MMU_INCLUDE := $(abspath $(MMU_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(MMU_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
MMU_HVL_DIRECTORY := $(abspath $(MMU_DIRECTORY)/hvl)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(MIPS32_1_DIRECTORY)/coprocessor_0/hdl/tlb.sv \
	$(MMU_HDL_DIRECTORY)/memory_management_unit.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(MMU_HVL_DIRECTORY)/interface/src/memory_management_unit_if.sv \
	$(MMU_HVL_DIRECTORY)/memory_management_unit_hvl_pkg.sv \
	$(MMU_HVL_DIRECTORY)/memory_management_unit_tb.sv
