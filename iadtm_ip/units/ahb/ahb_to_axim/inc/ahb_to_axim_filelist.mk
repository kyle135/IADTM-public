# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY            := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AHB_TO_AXIM_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/ahb/ahb_to_axim/hdl)
AHB_TO_AXIM_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/ahb/ahb_to_axim/inc)
AHB_TO_AXIM_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/ahb/ahb_to_axim/hvl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE    += $(AHB_TO_AXIM_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES  += \
        $(AHB_TO_AXIM_HDL_DIRECTORY)/ahb_to_axim.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES  += \
        $(AHB_TO_AXIM_HVL_DIRECTORY)/ahb_to_axim_tb.sv
