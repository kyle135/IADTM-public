# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
ECCMEMORY_HDL_DIRECTORY      := $(abspath $(IADTM_IP_DIRECTORY)/units/memory/ecc_memory/hdl)
ECCMEMORY_HDL_INCLUDE        := $(abspath $(IADTM_IP_DIRECTORY)/units/memory/ecc_memory/inc)
ECCMEMORY_HVL_DIRECTORY      := $(abspath $(IADTM_IP_DIRECTORY)/units/memory/ecc_memory/hvl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(ECCMEMORY_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(ECCMEMORY_HDL_DIRECTORY)/sky130_sram_1kbyte_1rw1r_8x1024_8_bb.v \
        $(ECCMEMORY_HDL_DIRECTORY)/ecc_memory.sv
export ALL_VERILOG_HVL_FILES += \
        $(ECCMEMORY_HVL_DIRECTORY)/ecc_memory_tb.sv
