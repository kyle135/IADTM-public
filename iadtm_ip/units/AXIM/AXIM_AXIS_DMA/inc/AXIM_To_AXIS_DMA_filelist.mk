#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_TO_AXIS_DMA_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_AXIS_DMA/hdl)
AXIM_TO_AXIS_DMA_HVL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_AXIS_DMA/hvl)
AXIM_TO_AXIS_DMA_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_AXIS_DMA/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/inc/asynchronous_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_to_fifo/inc/axim_to_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/axim_bram/inc/axim_bram_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/fifo_to_axis/inc/fifo_to_axis_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIS/axis_buffer/inc/axis_buffer_filelist.mk)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HDL_INCLUDE)
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Agent/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Config/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Driver/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Environment/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Monitor/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Predictor/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/ScoreBoard/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Sequence/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/SequenceItems/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Sequencer/src
export ALL_VERILOG_INCLUDE   += $(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Test/src
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(AXIM_TO_AXIS_DMA_HDL_DIRECTORY)/axim_to_axis_dma.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES += \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Interface/src/axim_to_axis_dma_interface.sv \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/axim_to_axis_dma_hvl_pkg.sv \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/axim_to_axis_dma_tb.sv
