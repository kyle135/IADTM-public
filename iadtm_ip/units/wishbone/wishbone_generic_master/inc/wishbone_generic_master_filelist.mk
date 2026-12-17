# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
WGM_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
WGM_HDL_DIRECTORY := $(abspath $(WGM_DIRECTORY)/hdl)
WGM_HVL_DIRECTORY := $(abspath $(WGM_DIRECTORY)/hvl)
WGM_INCLUDE       := $(abspath $(WGM_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(WGM_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(WGM_HDL_DIRECTORY)/wishbone_generic_master.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(WGM_HVL_DIRECTORY)/wishbone_generic_master_tb.sv
#----------------------------------------------------------------------------------------
# The bench checks the Wishbone port with the shared WishBone_if protocol checker
include $(abspath $(WGM_DIRECTORY)/../inc/wishbone_filelist.mk)
