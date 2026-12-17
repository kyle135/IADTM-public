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
APB_SDRAM_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_SDRAM_HDL_DIRECTORY := $(abspath $(APB_SDRAM_DIRECTORY)/hdl)
APB_SDRAM_HVL_DIRECTORY := $(abspath $(APB_SDRAM_DIRECTORY)/hvl)
APB_SDRAM_INCLUDE := $(abspath $(APB_SDRAM_DIRECTORY)/inc)
APB_DIRECTORY := $(abspath $(APB_SDRAM_DIRECTORY)/..)

include $(abspath $(IADTM_IP_DIRECTORY)/units/peripheral/sdram/inc/sdram_filelist.mk)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_SDRAM_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_DIRECTORY)/hdl/apb_hdl_pkg.sv \
	$(APB_SDRAM_HDL_DIRECTORY)/apb_sdram.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_SDRAM_HVL_DIRECTORY)/apb_sdram_tb.sv
