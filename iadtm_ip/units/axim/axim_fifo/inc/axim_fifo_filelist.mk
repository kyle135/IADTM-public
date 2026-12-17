# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_FIFO_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_fifo/hdl)
AXIM_FIFO_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_fifo/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
# Explicitly list HDL deps rather than including sub-unit filelists, to avoid
# pulling in their testbenches (HVL files) which would pollute this simulation.
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
AXIM_FIFO_HVL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_fifo/hvl)
export ALL_VERILOG_INCLUDE   += $(AXIM_FIFO_HDL_INCLUDE)
export ALL_VERILOG_INCLUDE   += $(abspath $(IADTM_IP_DIRECTORY)/units/basic_combinational_logic/code/gray_code)
export ALL_VERILOG_INCLUDE   += $(abspath $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/inc)
export ALL_VERILOG_INCLUDE   += $(abspath $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(abspath $(IADTM_IP_DIRECTORY)/units/basic_combinational_logic/code/gray_code/hdl/gray_code_decode.sv) \
        $(abspath $(IADTM_IP_DIRECTORY)/units/basic_combinational_logic/code/gray_code/hdl/gray_code_encode.sv) \
        $(abspath $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/hdl/two_stage_synchronizer.sv) \
        $(abspath $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/counter/hdl/counter.sv) \
        $(abspath $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/counter/hdl/binary_counter.sv) \
        $(abspath $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv) \
        $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_bram/hdl/axim_bram.sv) \
        $(AXIM_FIFO_HDL_DIRECTORY)/axim_fifo.sv
export ALL_VERILOG_HVL_FILES += \
        $(AXIM_FIFO_HVL_DIRECTORY)/axim_fifo_tb.sv
