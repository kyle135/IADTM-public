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
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/AsynchronousFIFO/inc/AsynchronousFIFO_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_To_FIFO/inc/AXIM_To_FIFO_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_BRAM/inc/AXIM_BRAM_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/FIFO_To_AXIS/inc/FIFO_To_AXIS_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/AXIS/AXIS_Buffer/inc/AXIS_Buffer_filelist.mk)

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
	$(AXIM_TO_AXIS_DMA_HDL_DIRECTORY)/AXIM_To_AXIS_DMA.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES += \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/Interface/src/AXIM_To_AXIS_DMA_Interface.sv \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/AXIM_To_AXIS_DMA_hvl_pkg.sv \
	$(AXIM_TO_AXIS_DMA_HVL_DIRECTORY)/AXIM_To_AXIS_DMA_tb.sv
