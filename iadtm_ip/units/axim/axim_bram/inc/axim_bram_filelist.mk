# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_BRAM_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_bram/hdl)
AXIM_BRAM_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_bram/inc)
#----------------------------------------------------------------------------------------
# Dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/inc/simple_dual_port_memory_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
AXIM_BRAM_HVL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_bram/hvl)
export ALL_VERILOG_INCLUDE   += $(AXIM_BRAM_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(AXIM_BRAM_HDL_DIRECTORY)/axim_bram.sv
export ALL_VERILOG_HVL_FILES += \
        $(AXIM_BRAM_HVL_DIRECTORY)/axim_bram_tb.sv
