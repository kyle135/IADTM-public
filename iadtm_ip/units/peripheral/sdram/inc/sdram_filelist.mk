#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
SDRAM_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
SDRAM_HDL_DIRECTORY  := $(abspath $(SDRAM_DIRECTORY)/hdl)
SDRAM_INCLUDE        := $(abspath $(SDRAM_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SDRAM_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SDRAM_HDL_DIRECTORY)/sdram_hy57v641620_controller.sv
