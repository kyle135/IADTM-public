#-------------------------------------------------------------------------------
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

AXIM_I2C_HDL_DIRECTORY         := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_i2c/hdl)
AXIM_I2C_HVL_DIRECTORY         := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_i2c/hvl)

export ALL_VERILOG_INCLUDE     +=

export ALL_VERILOG_HDL_FILES   += \
        $(AXIM_I2C_HDL_DIRECTORY)/axim_i2_c_master.sv

export ALL_VERILOG_HVL_FILES   += \
        $(AXIM_I2C_HVL_DIRECTORY)/axim_i2_c_master_tb.sv
