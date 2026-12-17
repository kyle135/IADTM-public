# Author: Kyle D. Gilsdorf
#-------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#-------------------------------------------------------------------------------
# Localism
SEVEN_SEGMENT_HDL_DIRECTORY  := $(abspath $(IADTM_IP_DIRECTORY)/units/display/seven_segment/hdl)
SEVEN_SEGMENT_HDL_INCLUDE    := $(abspath $(IADTM_IP_DIRECTORY)/units/display/seven_segment/inc)
SEVEN_SEGMENT_HVL_DIRECTORY  := $(abspath $(IADTM_IP_DIRECTORY)/units/display/seven_segment/hvl)
#-------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(SEVEN_SEGMENT_HDL_INCLUDE)
#-------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
        $(SEVEN_SEGMENT_HDL_DIRECTORY)/seven_segment.sv

export ALL_VERILOG_HVL_FILES += \
        $(SEVEN_SEGMENT_HVL_DIRECTORY)/seven_segment_tb.sv
