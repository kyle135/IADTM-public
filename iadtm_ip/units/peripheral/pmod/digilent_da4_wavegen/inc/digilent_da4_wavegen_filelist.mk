# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
DIGILENT_DA4_WAVEGEN_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
DIGILENT_DA4_WAVEGEN_HDL_DIRECTORY := $(abspath $(DIGILENT_DA4_WAVEGEN_DIRECTORY)/hdl)
DIGILENT_DA4_WAVEGEN_HVL_DIRECTORY := $(abspath $(DIGILENT_DA4_WAVEGEN_DIRECTORY)/hvl)
DIGILENT_DA4_WAVEGEN_INCLUDE       := $(abspath $(DIGILENT_DA4_WAVEGEN_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(DIGILENT_DA4_WAVEGEN_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DIGILENT_DA4_WAVEGEN_HDL_DIRECTORY)/da4_wavegen.v

ALL_VERILOG_HVL_FILES += \
	$(DIGILENT_DA4_WAVEGEN_HVL_DIRECTORY)/da4_wavegen_tb.sv
