#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
INSTRUCTIONDECODER_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

INSTRUCTIONDECODER_TOPS := InstructionDecoder
#----------------------------------------------------------------------------------------
# Localism
INSTRUCTIONDECODER_HDL_DIRECTORY := $(abspath $(INSTRUCTIONDECODER_DIRECTORY)/hdl)
INSTRUCTIONDECODER_HVL_DIRECTORY := $(abspath $(INSTRUCTIONDECODER_DIRECTORY)/hvl)
INSTRUCTIONDECODER_INCLUDE := $(abspath $(INSTRUCTIONDECODER_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE +=
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(INSTRUCTIONDECODER_INCLUDE)
ALL_VERILOG_INCLUDE += \
	$(INSTRUCTIONDECODER_DIRECTORY) \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/SequenceItems/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Config/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Sequence/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Sequencer/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Monitor/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Driver/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Predictor/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Agent/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/ScoreBoard/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Environment/src \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(IADTM_IP_DIRECTORY)/units/CPU/MIPS32_1/hdl/MIPS32_1_hdl_pkg.sv \
	$(INSTRUCTIONDECODER_HDL_DIRECTORY)/InstructionDecoder.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/Interface/src/InstructionDecoder_Interface.sv \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/InstructionDecoder_hvl_pkg.sv \
	$(INSTRUCTIONDECODER_HVL_DIRECTORY)/InstructionDecoder_tb.sv
