#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIS_TO_AXIM_DMA_HDL_DIRECTORY    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_axim_dma/hdl)
AXIS_TO_AXIM_DMA_HDL_INCLUDE      := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_axim_dma/inc)
#----------------------------------------------------------------------------------------
# Dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_fifo/inc/axis_to_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_axim/inc/fifo_to_axim_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_bram/inc/axim_bram_filelist.mk)

#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE   += $(AXIS_TO_AXIM_DMA_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(AXIS_TO_AXIM_DMA_HDL_DIRECTORY)/axis_to_axim_dma.sv
