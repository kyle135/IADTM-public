#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
#               licensed under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist fragment for apb_ps2_controller HDL/HVL sources.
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
APB_PS2_CONTROLLER_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_PS2_CONTROLLER_HDL_DIRECTORY := $(abspath $(APB_PS2_CONTROLLER_DIRECTORY)/hdl)
APB_PS2_CONTROLLER_HVL_DIRECTORY := $(abspath $(APB_PS2_CONTROLLER_DIRECTORY)/hvl)
APB_PS2_CONTROLLER_INCLUDE := $(abspath $(APB_PS2_CONTROLLER_DIRECTORY)/inc)
APB_DIRECTORY := $(abspath $(APB_PS2_CONTROLLER_DIRECTORY)/..)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_PS2_CONTROLLER_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_DIRECTORY)/hdl/apb_hdl_pkg.sv \
	$(APB_PS2_CONTROLLER_HDL_DIRECTORY)/apb_ps2_controller.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_PS2_CONTROLLER_HVL_DIRECTORY)/apb_ps2_controller_interface.sv \
	$(APB_PS2_CONTROLLER_HVL_DIRECTORY)/apb_ps2_controller_hvl_pkg.sv \
	$(APB_PS2_CONTROLLER_HVL_DIRECTORY)/apb_ps2_controller_uvm_tb.sv \
	$(APB_PS2_CONTROLLER_HVL_DIRECTORY)/apb_ps2_controller_tb.sv
