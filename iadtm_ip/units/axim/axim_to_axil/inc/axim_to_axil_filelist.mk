# Author: Kyle D. Gilsdorf
# FEAT-046: AXI4 to AXI4-Lite bridge
#-------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#-------------------------------------------------------------------------------
# Localism
AXIM_TO_AXIL_HDL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_to_axil/hdl)
AXIM_TO_AXIL_HDL_INCLUDE     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_to_axil/inc)
AXIM_TO_AXIL_HVL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_to_axil/hvl)
#-------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIL_HDL_INCLUDE)
#-------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(AXIM_TO_AXIL_HDL_DIRECTORY)/axim_to_axil.sv

export ALL_VERILOG_HVL_FILES += \
        $(AXIM_TO_AXIL_HVL_DIRECTORY)/axim_to_axil_tb.sv
