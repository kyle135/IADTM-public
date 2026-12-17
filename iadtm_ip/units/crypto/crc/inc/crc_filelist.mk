# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
CRC_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
CRC_HDL_DIRECTORY  := $(abspath $(CRC_DIRECTORY)/hdl)
CRC_HVL_DIRECTORY  := $(abspath $(CRC_DIRECTORY)/hvl)
CRC_INCLUDE        := $(abspath $(CRC_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(CRC_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(CRC_HDL_DIRECTORY)/crc.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(CRC_HVL_DIRECTORY)/crc_tb.sv
