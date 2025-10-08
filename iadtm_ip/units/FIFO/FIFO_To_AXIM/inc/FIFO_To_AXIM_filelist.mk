#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
FIFO_TO_AXIM_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/FIFO_To_AXIM/hdl)
FIFO_TO_AXIM_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/FIFO_To_AXIM/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/inc/AsynchronousFIFO_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_BRAM/inc/AXIM_BRAM_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIS/AXIS_Buffer/inc/AXIS_Buffer_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(FIFO_TO_AXIM_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(FIFO_TO_AXIM_HDL_DIRECTORY)/FIFO_To_AXIM.sv
