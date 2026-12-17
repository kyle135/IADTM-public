# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
I2C_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
I2C_HDL_DIRECTORY  := $(abspath $(I2C_DIRECTORY)/hdl)
I2C_INCLUDE        := $(abspath $(I2C_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(I2C_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(I2C_HDL_DIRECTORY)/i2c_master.sv \
	$(I2C_HDL_DIRECTORY)/i2c_slave.sv
