#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
ASYNCHRONOUSFIFO_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/hdl)
ASYNCHRONOUSFIFO_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/inc)

include $(IADTM_IP_DIRECTORY)/units/Code/GrayCode/inc/GrayCode_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/Synchronizer/TwoStageSynchronizer/inc/TwoStageSynchronizer_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/Counter/inc/Counter_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/Memory/SimpleDualPortMemory/inc/SimpleDualPortMemory_filelist.mk

#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE     += $(ASYNCHRONOUSFIFO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(ASYNCHRONOUSFIFO_HDL_DIRECTORY)/AsynchronousFIFO.sv
