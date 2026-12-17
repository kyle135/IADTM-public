# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# File list for adau1761 (ADAU1761 codec setup and I2S playback). Pulls in i2c_master.
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
ADAU1761_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
ADAU1761_HDL_DIRECTORY := $(abspath $(ADAU1761_DIRECTORY)/hdl)
I2C_HDL_DIRECTORY_A    := $(IADTM_IP_DIRECTORY)/units/peripheral/i2c/hdl
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(I2C_HDL_DIRECTORY_A)/i2c_master.sv \
	$(ADAU1761_HDL_DIRECTORY)/adau1761_out.sv
