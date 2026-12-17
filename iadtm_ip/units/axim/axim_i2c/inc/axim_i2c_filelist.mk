# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY            := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_I2C_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_i2c/hdl)
AXIM_I2C_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_i2c/inc)
AXIM_I2C_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_i2c/hvl)

include $(abspath $(IADTM_IP_DIRECTORY)/units/peripheral/i2c/inc/i2c_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE    += $(AXIM_I2C_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES  += \
        $(AXIM_I2C_HDL_DIRECTORY)/axim_i2c.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES  += \
        $(AXIM_I2C_HVL_DIRECTORY)/axim_i2c_tb.sv
