# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY               := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
FIFO_SYNCHRONOUS_HDL_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_synchronous/hdl)
FIFO_SYNCHRONOUS_HVL_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_synchronous/hvl)
FIFO_SYNCHRONOUS_HDL_INCLUDE         := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_synchronous/inc)

#----------------------------------------------------------------------------------------
# Cross-unit dependencies. fifo_synchronous instantiates simple_dual_port_memory
# for storage; pull in its filelist so the storage HDL ships transparently.
include $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/inc/simple_dual_port_memory_filelist.mk

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(FIFO_SYNCHRONOUS_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
    $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/counter/hdl/counter.sv \
    $(FIFO_SYNCHRONOUS_HDL_DIRECTORY)/fifo_synchronous.sv \
    $(FIFO_SYNCHRONOUS_HVL_DIRECTORY)/fifo_synchronous_hvl_pkg.sv

export ALL_VERILOG_HVL_FILES   += \
    $(FIFO_SYNCHRONOUS_HVL_DIRECTORY)/interface/src/fifo_synchronous_interface.sv \
    $(FIFO_SYNCHRONOUS_HVL_DIRECTORY)/fifo_synchronous_uvm_tb.sv
