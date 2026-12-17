# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
TWOSTAGESYNCHRONIZER_HDL_DIRECTORY   := $(abspath $(MAKEFILE_DIRECTORY)/../hdl)
TWOSTAGESYNCHRONIZER_HDL_INCLUDE     := $(abspath $(MAKEFILE_DIRECTORY))
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(TWOSTAGESYNCHRONIZER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
TWOSTAGESYNCHRONIZER_HVL_DIRECTORY   := $(abspath $(MAKEFILE_DIRECTORY)/../hvl)
export ALL_VERILOG_INCLUDE   += $(TWOSTAGESYNCHRONIZER_HVL_DIRECTORY)
export ALL_VERILOG_HDL_FILES += \
        $(TWOSTAGESYNCHRONIZER_HDL_DIRECTORY)/two_stage_synchronizer.sv
export ALL_VERILOG_HVL_FILES += \
        $(TWOSTAGESYNCHRONIZER_HVL_DIRECTORY)/two_stage_synchronizer_tb.sv
