#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the floating_point_arithmetic IP.
#               Includes all sub-unit HDL files, the top-level integration
#               module, and the per-unit HVL testbenches.
#
#   ALL_VERILOG_HDL_FILES — synthesis + simulation files
#   ALL_VERILOG_HVL_FILES — simulation-only files
#------------------------------------------------------------------------------
# Locate this makefile.
FLOATINGPOINTARITHMETIC_INC_CURRENT_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
FLOATINGPOINTARITHMETIC_INC_MAKEFILE_DIRECTORY  := $(dir $(FLOATINGPOINTARITHMETIC_INC_CURRENT_MAKEFILE))
FLOATINGPOINTARITHMETIC_DIRECTORY               := $(abspath $(FLOATINGPOINTARITHMETIC_INC_MAKEFILE_DIRECTORY)/..)
#------------------------------------------------------------------------------
# Top-level module name
FLOATINGPOINTARITHMETIC_TOPS := floating_point
#------------------------------------------------------------------------------
# Directory short-hands
FLOATINGPOINTARITHMETIC_HDL_DIRECTORY      := $(abspath $(FLOATINGPOINTARITHMETIC_DIRECTORY)/hdl)
FLOATINGPOINTARITHMETIC_HVL_DIRECTORY      := $(abspath $(FLOATINGPOINTARITHMETIC_DIRECTORY)/hvl)
FLOATINGPOINTARITHMETIC_INCLUDE            := $(abspath $(FLOATINGPOINTARITHMETIC_DIRECTORY)/inc)
FLOATINGPOINTARITHMETIC_ADD_SUB_HDL        := $(abspath $(FLOATINGPOINTARITHMETIC_DIRECTORY)/add_subtract/hdl)
FLOATINGPOINTARITHMETIC_COMPARE_HDL        := $(abspath $(FLOATINGPOINTARITHMETIC_DIRECTORY)/compare/hdl)
FLOATINGPOINTARITHMETIC_MULTIPLY_HDL       := $(abspath $(FLOATINGPOINTARITHMETIC_DIRECTORY)/multiply/hdl)
FLOATINGPOINTARITHMETIC_DIVIDE_HDL         := $(abspath $(FLOATINGPOINTARITHMETIC_DIRECTORY)/divide/hdl)
#------------------------------------------------------------------------------
# Verilog include directories
ALL_VERILOG_INCLUDE += $(FLOATINGPOINTARITHMETIC_INCLUDE)
#------------------------------------------------------------------------------
# HDL files (compile order: pkg → sub-units → top-level integration)
ALL_VERILOG_HDL_FILES += \
	$(FLOATINGPOINTARITHMETIC_HDL_DIRECTORY)/floating_point_hdl_pkg.sv \
	$(FLOATINGPOINTARITHMETIC_ADD_SUB_HDL)/floating_point_add_subtract.sv \
	$(FLOATINGPOINTARITHMETIC_COMPARE_HDL)/floating_point_compare.sv \
	$(FLOATINGPOINTARITHMETIC_MULTIPLY_HDL)/floating_point_multiply.sv \
	$(FLOATINGPOINTARITHMETIC_DIVIDE_HDL)/floating_point_divide.sv \
	$(FLOATINGPOINTARITHMETIC_HDL_DIRECTORY)/floating_point.sv
#------------------------------------------------------------------------------
# HVL files (top-level directed testbench only)
ALL_VERILOG_HVL_FILES += \
	$(FLOATINGPOINTARITHMETIC_HVL_DIRECTORY)/floating_point_hvl_pkg.sv \
	$(FLOATINGPOINTARITHMETIC_HVL_DIRECTORY)/floating_point_tb.sv
