# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Locate our top-level paths
#------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
APB_I2C_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_I2C_HDL_DIRECTORY := $(abspath $(APB_I2C_DIRECTORY)/hdl)
APB_I2C_HVL_DIRECTORY := $(abspath $(APB_I2C_DIRECTORY)/hvl)
APB_I2C_INCLUDE := $(abspath $(APB_I2C_DIRECTORY)/inc)
APB_DIRECTORY := $(abspath $(APB_I2C_DIRECTORY)/..)

include $(abspath $(IADTM_IP_DIRECTORY)/units/peripheral/i2c/inc/i2c_filelist.mk)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_I2C_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_DIRECTORY)/hdl/apb_hdl_pkg.sv \
	$(APB_I2C_HDL_DIRECTORY)/apb_i2c.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_I2C_HVL_DIRECTORY)/apb_i2c_tb.sv
