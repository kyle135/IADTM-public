# Author: Kyle D. Gilsdorf
#-------------------------------------------------------------------------------
AVALON_MM_INC_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
AVALON_MM_INC_DIR         := $(dir $(AVALON_MM_INC_MAKEFILE))
AVALON_MM_HDL_DIRECTORY   := $(abspath $(AVALON_MM_INC_DIR)/../hdl)
AVALON_MM_HVL_DIRECTORY   := $(abspath $(AVALON_MM_INC_DIR)/../hvl)

export ALL_VERILOG_INCLUDE   +=

export ALL_VERILOG_HDL_FILES += \
	$(AVALON_MM_HDL_DIRECTORY)/avalon_memory_mapped.sv

export ALL_VERILOG_HVL_FILES += \
	$(AVALON_MM_HVL_DIRECTORY)/avalon_memory_mapped_tb.sv
