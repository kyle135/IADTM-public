#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_I2C_HDL_DIRECTORY          := $(abspath $(IADTM_IP_DIRECTORY)/axim_i2c/hdl)
AXIM_I2C_HDL_INCLUDE            := $(abspath $(IADTM_IP_DIRECTORY)/axim_i2c/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE      += $(AXIM_I2C_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(AXIM_I2C_HDL_DIRECTORY)/AXIM_Mux.sv
