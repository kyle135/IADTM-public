# Author: Kyle D. Gilsdorf


# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
BASICCOMBINATIONALLOGIC_INC_CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
BASICCOMBINATIONALLOGIC_INC_MAKEFILE_DIRECTORY= $(dir $(BASICCOMBINATIONALLOGIC_INC_CURRENT_MAKEFILE))
BASICCOMBINATIONALLOGIC_DIRECTORY := $(abspath $(BASICCOMBINATIONALLOGIC_INC_MAKEFILE_DIRECTORY)/..)
BASICCOMBINATIONALLOGIC_HDL_DIRECTORY := $(abspath $(BASICCOMBINATIONALLOGIC_DIRECTORY)/hdl)
BASICCOMBINATIONALLOGIC_HVL_DIRECTORY := $(abspath $(BASICCOMBINATIONALLOGIC_DIRECTORY)/hvl)


include $(BASICCOMBINATIONALLOGIC_DIRECTORY)/bit_wise/inc/bit_wise_filelist.mk
include $(BASICCOMBINATIONALLOGIC_DIRECTORY)/logical/inc/logical_filelist.mk
include $(BASICCOMBINATIONALLOGIC_DIRECTORY)/unary/inc/unary_filelist.mk

