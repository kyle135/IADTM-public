# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
WISHBONE_ARBITER_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
WISHBONE_ARBITER_HDL_DIRECTORY := $(abspath $(WISHBONE_ARBITER_DIRECTORY)/hdl)
WISHBONE_ARBITER_HVL_DIRECTORY := $(abspath $(WISHBONE_ARBITER_DIRECTORY)/hvl)
WISHBONE_ARBITER_INCLUDE       := $(abspath $(WISHBONE_ARBITER_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(WISHBONE_ARBITER_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(WISHBONE_ARBITER_HDL_DIRECTORY)/wishbone_address_decoder.sv \
	$(WISHBONE_ARBITER_HDL_DIRECTORY)/wishbone_arbiter.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(WISHBONE_ARBITER_HVL_DIRECTORY)/wishbone_arbiter_tb.sv
