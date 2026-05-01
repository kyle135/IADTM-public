#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
FIFO_TO_AXIM_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_axim/hdl)
FIFO_TO_AXIM_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_axim/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
include $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_asynchronous/inc/asynchronous_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_bram/inc/axim_bram_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/inc/axis_buffer_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
FIFO_TO_AXIM_HVL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_axim/hvl)
export ALL_VERILOG_INCLUDE   += $(FIFO_TO_AXIM_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(FIFO_TO_AXIM_HDL_DIRECTORY)/fifo_to_axim.sv
export ALL_VERILOG_HVL_FILES += \
        $(FIFO_TO_AXIM_HVL_DIRECTORY)/fifo_to_axim_tb.sv
