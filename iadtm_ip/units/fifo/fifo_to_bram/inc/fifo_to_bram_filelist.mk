# Author: Kyle D. Gilsdorf
#-------------------------------------------------------------------------------
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

FIFO_TO_BRAM_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_bram/hdl)
FIFO_TO_BRAM_HVL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_bram/hvl)

export ALL_VERILOG_INCLUDE     +=

export ALL_VERILOG_HDL_FILES   += \
        $(FIFO_TO_BRAM_HDL_DIRECTORY)/fifo_to_bram.sv

export ALL_VERILOG_HVL_FILES   += \
        $(FIFO_TO_BRAM_HVL_DIRECTORY)/fifo_to_bram_tb.sv
