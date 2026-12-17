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
APB_VGA_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_VGA_HDL_DIRECTORY := $(abspath $(APB_VGA_DIRECTORY)/hdl)
APB_VGA_HVL_DIRECTORY := $(abspath $(APB_VGA_DIRECTORY)/hvl)
APB_VGA_INCLUDE := $(abspath $(APB_VGA_DIRECTORY)/inc)

include $(abspath $(IADTM_IP_DIRECTORY)/units/display/vga/inc/vga_filelist.mk)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_VGA_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_VGA_HDL_DIRECTORY)/apb_vga.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_VGA_HVL_DIRECTORY)/apb_vga_tb.sv
