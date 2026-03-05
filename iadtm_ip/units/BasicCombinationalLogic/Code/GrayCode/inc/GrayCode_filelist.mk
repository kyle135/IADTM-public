#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
GRAYCODE_HDL_DIRECTORY         := $(abspath $(MAKEFILE_DIRECTORY)/../hdl)
GRAYCODE_HDL_INCLUDE           := $(abspath $(MAKEFILE_DIRECTORY))
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(GRAYCODE_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(GRAYCODE_HDL_DIRECTORY)/GrayCodeDecode.sv \
	$(GRAYCODE_HDL_DIRECTORY)/GrayCodeEncode.sv
