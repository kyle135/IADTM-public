# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE                := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY              := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY              := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
TRUEDUALPORTMEMORY_HDL_DIRECTORY:= $(abspath $(IADTM_IP_DIRECTORY)/units/memory/true_dual_port_memory/hdl)
TRUEDUALPORTMEMORY_HDL_INCLUDE  := $(abspath $(IADTM_IP_DIRECTORY)/units/memory/true_dual_port_memory/inc)
#-------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(TRUEDUALPORTMEMORY_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
TRUEDUALPORTMEMORY_HVL_DIRECTORY:= $(abspath $(TRUEDUALPORTMEMORY_HDL_DIRECTORY)/../hvl)
export ALL_VERILOG_INCLUDE   += $(TRUEDUALPORTMEMORY_HVL_DIRECTORY)
export ALL_VERILOG_HDL_FILES += \
        $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/hdl/sky130_sram_1kbyte_1rw1r_32x256_8_bb.v \
        $(TRUEDUALPORTMEMORY_HDL_DIRECTORY)/true_dual_port_memory.sv \
        $(TRUEDUALPORTMEMORY_HDL_DIRECTORY)/tdp_cdc_fifo.sv
export ALL_VERILOG_HVL_FILES += \
        $(TRUEDUALPORTMEMORY_HVL_DIRECTORY)/true_dual_port_memory_tb.sv
