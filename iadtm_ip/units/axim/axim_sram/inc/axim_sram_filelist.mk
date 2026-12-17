# Author: Kyle D. Gilsdorf
#-------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#-------------------------------------------------------------------------------
# Localism
AXIM_SRAM_HDL_DIRECTORY      := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_sram/hdl)
AXIM_SRAM_HDL_INCLUDE        := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_sram/inc)
AXIM_SRAM_HVL_DIRECTORY      := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_sram/hvl)
#-------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(AXIM_SRAM_HDL_INCLUDE)
#-------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(AXIM_SRAM_HDL_DIRECTORY)/sram_controller.sv \
        $(AXIM_SRAM_HDL_DIRECTORY)/axim_sram.sv

export ALL_VERILOG_HVL_FILES += \
        $(AXIM_SRAM_HVL_DIRECTORY)/axim_sram_tb.sv
