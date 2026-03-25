#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
ASYNCHRONOUSFIFO_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/hdl)
ASYNCHRONOUSFIFO_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/hvl)
ASYNCHRONOUSFIFO_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/inc)

include $(IADTM_IP_DIRECTORY)/units/BasicCombinationalLogic/Code/GrayCode/inc/GrayCode_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/BasicSynchronousLogic/Synchronizer/TwoStageSynchronizer/inc/TwoStageSynchronizer_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/BasicSynchronousLogic/Counter/inc/Counter_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/Memory/SimpleDualPortMemory/inc/SimpleDualPortMemory_filelist.mk

#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE     += \
	$(ASYNCHRONOUSFIFO_HDL_INCLUDE) \
	$(ASYNCHRONOUSFIFO_HVL_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES   += \
	$(ASYNCHRONOUSFIFO_HDL_DIRECTORY)/AsynchronousFIFO.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (compile order: interface -> package -> testbench)
export ALL_VERILOG_HVL_FILES   += \
	$(ASYNCHRONOUSFIFO_HVL_DIRECTORY)/Interface/src/AsynchronousFIFOInterface.sv \
	$(ASYNCHRONOUSFIFO_HVL_DIRECTORY)/AsynchronousFIFOHDL_pkg.sv \
	$(ASYNCHRONOUSFIFO_HVL_DIRECTORY)/AsynchronousFIFO_tb.sv
