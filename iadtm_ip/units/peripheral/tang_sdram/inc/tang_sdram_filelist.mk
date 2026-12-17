# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
TANG_SDRAM_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
TANG_SDRAM_HDL_DIRECTORY := $(abspath $(TANG_SDRAM_DIRECTORY)/hdl)
TANG_SDRAM_INCLUDE       := $(abspath $(TANG_SDRAM_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# The controller engine (sdram_512m16_controller) comes from the shared SDRAM unit.
include $(abspath $(IADTM_IP_DIRECTORY)/units/peripheral/sdram/inc/sdram_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(TANG_SDRAM_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(TANG_SDRAM_HDL_DIRECTORY)/tang_sdram.sv
