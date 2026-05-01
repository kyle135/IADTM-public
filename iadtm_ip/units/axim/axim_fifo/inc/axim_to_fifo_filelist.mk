#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_TO_FIFO_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_fifo/hdl)
AXIM_TO_FIFO_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_fifo/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
include $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_asynchronous/inc/asynchronous_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_bram/inc/axim_bram_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_axis/inc/fifo_to_axis_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/inc/axis_buffer_filelist.mk)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
AXIM_TO_FIFO_HVL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_fifo/hvl)
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_FIFO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(AXIM_TO_FIFO_HDL_DIRECTORY)/axim_to_fifo.sv
export ALL_VERILOG_HVL_FILES += \
        $(AXIM_TO_FIFO_HVL_DIRECTORY)/axim_to_fifo_tb.sv
