#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
GRAYCODE_HDL_DIRECTORY         := $(abspath $(IADTM_IP_DIRECTORY)/units/Code/GrayCode/hdl)
GRAYCODE_HDL_INCLUDE           := $(abspath $(IADTM_IP_DIRECTORY)/units/Code/GrayCode/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(GRAYCODE_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(GRAYCODE_HDL_DIRECTORY)/GrayCodeDecode.sv \
	$(GRAYCODE_HDL_DIRECTORY)/GrayCodeEncode.sv
