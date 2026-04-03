#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
<<<<<<< HEAD:iadtm_ip/units/AXIM/AXIM_AXIS_DMA/inc/AXIM_To_AXIS_DMA_filelist.mk
AXIM_TO_AXIS_DMA_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_axis_dma/hdl)
AXIM_TO_AXIS_DMA_HVL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_axis_dma/hvl)
AXIM_TO_AXIS_DMA_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_axis_dma/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/inc/asynchronous_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_fifo/inc/axim_to_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_bram/inc/axim_bram_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/fifo_to_axis/inc/fifo_to_axis_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIS/axis_buffer/inc/axis_buffer_filelist.mk)
=======
AXIM_TO_AXIS_DMA_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_axis_dma/hdl)
AXIM_TO_AXIS_DMA_HVL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_axis_dma/hvl)
AXIM_TO_AXIS_DMA_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_axis_dma/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
include $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_asynchronous/inc/asynchronous_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_fifo/inc/axim_to_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_bram/inc/axim_bram_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_axis/inc/fifo_to_axis_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/inc/axis_buffer_filelist.mk)
>>>>>>> recover-detached-work:iadtm_ip/units/axim/AXIM_AXIS_DMA/inc/AXIM_To_AXIS_DMA_filelist.mk

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HDL_INCLUDE)
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/agent/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/config/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/driver/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/environment/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/monitor/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/predictor/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/score_board/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/sequence/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/sequence_items/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/sequencer/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(AXIM_TO_AXIS_DMA_HDL_DIRECTORY)/axim_to_axis_dma.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES += \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/interface/src/axim_to_axis_dma_interface.sv \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/axim_to_axis_dma_hvl_pkg.sv \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/axim_to_axis_dma_tb.sv
