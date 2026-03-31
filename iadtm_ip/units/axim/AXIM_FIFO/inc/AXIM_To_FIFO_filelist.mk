#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_TO_FIFO_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_to_fifo/hdl)
AXIM_TO_FIFO_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_to_fifo/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/inc/asynchronous_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_bram/inc/axim_bram_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/fifo_to_axis/inc/fifo_to_axis_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIS/axis_buffer/inc/axis_buffer_filelist.mk)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_FIFO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(AXIM_TO_FIFO_HDL_DIRECTORY)/axim_to_fifo.sv
