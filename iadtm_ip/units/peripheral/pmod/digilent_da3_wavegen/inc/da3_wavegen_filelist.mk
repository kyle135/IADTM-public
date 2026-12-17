# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
DA3_WAVEGEN_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
DA3_WAVEGEN_HDL_DIRECTORY := $(abspath $(DA3_WAVEGEN_DIRECTORY)/hdl)
DA3_WAVEGEN_HVL_DIRECTORY := $(abspath $(DA3_WAVEGEN_DIRECTORY)/hvl)
DA3_WAVEGEN_INCLUDE       := $(abspath $(DA3_WAVEGEN_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(DA3_WAVEGEN_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DA3_WAVEGEN_HDL_DIRECTORY)/da3_wavegen.v

ALL_VERILOG_HVL_FILES += \
	$(DA3_WAVEGEN_HVL_DIRECTORY)/da3_wavegen_tb.sv
