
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
MEMORY_MANAGEMENT_UNIT_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
MIPS32_1_DIRECTORY := $(abspath $(MEMORY_MANAGEMENT_UNIT_DIRECTORY)/..)

MEMORY_MANAGEMENT_UNIT_TOPS := memory_management_unit
#----------------------------------------------------------------------------------------
# Localism
MEMORY_MANAGEMENT_UNIT_HDL_DIRECTORY := $(abspath $(MEMORY_MANAGEMENT_UNIT_DIRECTORY)/hdl)
MEMORY_MANAGEMENT_UNIT_INCLUDE := $(abspath $(MEMORY_MANAGEMENT_UNIT_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(MEMORY_MANAGEMENT_UNIT_INCLUDE)
#----------------------------------------------------------------------------------------
MEMORY_MANAGEMENT_UNIT_HVL_DIRECTORY := $(abspath $(MEMORY_MANAGEMENT_UNIT_DIRECTORY)/hvl)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
	$(MIPS32_1_DIRECTORY)/coprocessor_0/hdl/tlb.sv \
	$(MEMORY_MANAGEMENT_UNIT_HDL_DIRECTORY)/memory_management_unit.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(MEMORY_MANAGEMENT_UNIT_HVL_DIRECTORY)/interface/src/memory_management_unit_if.sv \
	$(MEMORY_MANAGEMENT_UNIT_HVL_DIRECTORY)/memory_management_unit_hvl_pkg.sv \
	$(MEMORY_MANAGEMENT_UNIT_HVL_DIRECTORY)/memory_management_unit_tb.sv
