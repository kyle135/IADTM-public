# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
FIFO_ASYNCHRONOUS_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_asynchronous/hdl)
FIFO_ASYNCHRONOUS_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_asynchronous/hvl)
FIFO_ASYNCHRONOUS_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_asynchronous/inc)

include $(IADTM_IP_DIRECTORY)/units/basic_combinational_logic/code/gray_code/inc/gray_code_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/inc/two_stage_synchronizer_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/counter/inc/counter_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/memory/true_dual_port_memory/inc/true_dual_port_memory_filelist.mk

#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE     += \
	$(FIFO_ASYNCHRONOUS_HDL_INCLUDE) \
	$(FIFO_ASYNCHRONOUS_HVL_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES   += \
	$(FIFO_ASYNCHRONOUS_HDL_DIRECTORY)/fifo_asynchronous.sv

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (compile order: interface -> package -> testbench)
export ALL_VERILOG_HVL_FILES   += \
	$(FIFO_ASYNCHRONOUS_HVL_DIRECTORY)/fifo_asynchronous_hvl_pkg.sv \
	$(FIFO_ASYNCHRONOUS_HVL_DIRECTORY)/interface/src/fifo_asynchronous_interface.sv \
	$(FIFO_ASYNCHRONOUS_HVL_DIRECTORY)/fifo_asynchronous_tb.sv \
	$(FIFO_ASYNCHRONOUS_HVL_DIRECTORY)/fifo_asynchronous_uvm_tb.sv
