# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
WBA_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
WBA_HDL_DIRECTORY := $(abspath $(WBA_DIRECTORY)/hdl)
WBA_HVL_DIRECTORY := $(abspath $(WBA_DIRECTORY)/hvl)
WBA_INCLUDE       := $(abspath $(WBA_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(WBA_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(WBA_HDL_DIRECTORY)/wishbone_bus_arbiter.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files. The bench's read-modify-write test drives the arbiter from
# wishbone_generic_master instances, so that RTL is listed here as a bench dependency.
ALL_VERILOG_HVL_FILES += \
	$(abspath $(WBA_DIRECTORY)/../wishbone_generic_master/hdl)/wishbone_generic_master.sv \
	$(WBA_HVL_DIRECTORY)/wishbone_bus_arbiter_tb.sv
#----------------------------------------------------------------------------------------
# The bench checks the slave port and every master port with the shared WishBone_if
# protocol checker
include $(abspath $(WBA_DIRECTORY)/../inc/wishbone_filelist.mk)
