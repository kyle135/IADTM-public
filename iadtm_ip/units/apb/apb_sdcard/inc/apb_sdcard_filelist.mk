#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
#               licensed under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist fragment for apb_sdcard HDL/HVL sources.
#------------------------------------------------------------------------------
#------------------------------------------------------------------------------
# Locate our top-level paths
#------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
APB_SDCARD_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_SDCARD_HDL_DIRECTORY := $(abspath $(APB_SDCARD_DIRECTORY)/hdl)
APB_SDCARD_HVL_DIRECTORY := $(abspath $(APB_SDCARD_DIRECTORY)/hvl)
APB_SDCARD_INCLUDE := $(abspath $(APB_SDCARD_DIRECTORY)/inc)
APB_DIRECTORY := $(abspath $(APB_SDCARD_DIRECTORY)/..)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_SDCARD_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_SDCARD_HDL_DIRECTORY)/sd_sdio_core.sv \
	$(APB_SDCARD_HDL_DIRECTORY)/apb_sdcard.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_SDCARD_HVL_DIRECTORY)/apb_sdcard_tb.sv
