# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIS_TO_AXIM_DMA_HDL_DIRECTORY    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_axim_dma/hdl)
AXIS_TO_AXIM_DMA_HDL_INCLUDE      := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_axim_dma/inc)
AXIS_TO_AXIM_DMA_HVL_DIRECTORY    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_axim_dma/hvl)
#----------------------------------------------------------------------------------------
# Dependencies (include sibling-unit filelists where they are clean; inline
# the bare HDL otherwise so we don't drag in their UVM-skeleton testbenches
# or stub HVL files that don't compile standalone — see fifo_asynchronous).
include $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_fifo/inc/axis_to_fifo_filelist.mk)

# fifo_asynchronous + its raw deps — inlined.
AXIS_TO_AXIM_DMA_DEPS_DIR := $(abspath $(IADTM_IP_DIRECTORY)/units)
export ALL_VERILOG_HDL_FILES += \
	$(AXIS_TO_AXIM_DMA_DEPS_DIR)/basic_combinational_logic/code/gray_code/hdl/gray_code_decode.sv \
	$(AXIS_TO_AXIM_DMA_DEPS_DIR)/basic_combinational_logic/code/gray_code/hdl/gray_code_encode.sv \
	$(AXIS_TO_AXIM_DMA_DEPS_DIR)/basic_synchronous_logic/synchronizer/two_stage_synchronizer/hdl/two_stage_synchronizer.sv \
	$(AXIS_TO_AXIM_DMA_DEPS_DIR)/basic_synchronous_logic/counter/hdl/binary_counter.sv \
	$(AXIS_TO_AXIM_DMA_DEPS_DIR)/basic_synchronous_logic/counter/hdl/counter.sv \
	$(AXIS_TO_AXIM_DMA_DEPS_DIR)/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(AXIS_TO_AXIM_DMA_DEPS_DIR)/fifo/fifo_asynchronous/hdl/fifo_asynchronous.sv

#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE   += $(AXIS_TO_AXIM_DMA_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(AXIS_TO_AXIM_DMA_HDL_DIRECTORY)/axis_dma_write_engine.sv \
	$(AXIS_TO_AXIM_DMA_HDL_DIRECTORY)/axis_dma_read_engine.sv \
	$(AXIS_TO_AXIM_DMA_HDL_DIRECTORY)/axis_dma_stream_out.sv \
	$(AXIS_TO_AXIM_DMA_HDL_DIRECTORY)/axis_to_axim_dma.sv

export ALL_VERILOG_HVL_FILES += \
	$(AXIS_TO_AXIM_DMA_HVL_DIRECTORY)/axis_to_axim_dma_tb.sv
