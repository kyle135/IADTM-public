#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
#-----------------------------------------------------------------------------
# Locate our damn selves.
instruction_decoder_tops := instruction_decoder
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
INSTRUCTION_DECODER_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

INSTRUCTION_DECODER_TOPS := instruction_decoder
INSTRUCTION_DECODER_HDL_DIRECTORY := $(abspath $(INSTRUCTION_DECODER_DIRECTORY)/hdl)
INSTRUCTION_DECODER_HVL_DIRECTORY := $(abspath $(INSTRUCTION_DECODER_DIRECTORY)/hvl)
INSTRUCTION_DECODER_INCLUDE := $(abspath $(INSTRUCTION_DECODER_DIRECTORY)/inc)
ALL_VERILOG_INCLUDE += $(INSTRUCTION_DECODER_INCLUDE)
ALL_VERILOG_INCLUDE += \
	$(INSTRUCTION_DECODER_DIRECTORY) \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/sequence_items/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/config/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/sequence/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/sequencer/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/monitor/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/driver/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/predictor/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/agent/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/score_board/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/environment/src \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
	$(IADTM_IP_DIRECTORY)/units/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv \
	$(INSTRUCTION_DECODER_HDL_DIRECTORY)/instruction_decoder.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/interface/src/instruction_decoder_interface.sv \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/instruction_decoder_hvl_pkg.sv \
	$(INSTRUCTION_DECODER_HVL_DIRECTORY)/instruction_decoder_tb.sv
