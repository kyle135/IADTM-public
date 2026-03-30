#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
# - XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# - XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# - XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#------------------------------------------------------------------------------
# Locate our damn selves.
#------------------------------------------------------------------------------
FLOATINGPOINTARITHMETIC_INC_CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
FLOATINGPOINTARITHMETIC_INC_MAKEFILE_DIRECTORY := $(dir $(FLOATINGPOINTARITHMETIC_INC_CURRENT_MAKEFILE))
FLOATINGPOINTARITHMETIC_DIRECTORY := $(abspath $(FLOATINGPOINTARITHMETIC_INC_MAKEFILE_DIRECTORY)/..)
#------------------------------------------------------------------------------
# Top Level Module Names
FLOATINGPOINTARITHMETIC_TOPS := \
	floating_point_add_subtract \
	floating_point_compare \
	floating_point_divide \
	floating_point_multiply
#----------------------------------------------------------------------------------------
# Localism
FLOATINGPOINTARITHMETIC_HDL_DIRECTORY := $(abspath $(FLOATINGPOINTARITHMETIC_INC_MAKEFILE_DIRECTORY)/hdl)
FLOATINGPOINTARITHMETIC_HVL_DIRECTORY := $(abspath $(FLOATINGPOINTARITHMETIC_INC_MAKEFILE_DIRECTORY)/hvl)
FLOATINGPOINTARITHMETIC_INCLUDE := $(abspath $(FLOATINGPOINTARITHMETIC_INC_MAKEFILE_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Inclusionism
# TODO: add/inc/add_filelist.mk does not exist yet
# include $(FLOATINGPOINTARITHMETIC_DIRECTORY)/units/add/inc/add_filelist.mk
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE += $(FLOATINGPOINTARITHMETIC_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(FLOATINGPOINTARITHMETIC_HDL_DIRECTORY)/floating_point_add_subtract.sv \
	$(FLOATINGPOINTARITHMETIC_HDL_DIRECTORY)/floating_point_compare.sv \
	$(FLOATINGPOINTARITHMETIC_HDL_DIRECTORY)/floating_point_divide.sv \
	$(FLOATINGPOINTARITHMETIC_HDL_DIRECTORY)/floating_point_multiply.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(FLOATINGPOINTARITHMETIC_HVL_DIRECTORY)/floating_point_add_subtract_tb.sv \
	$(FLOATINGPOINTARITHMETIC_HVL_DIRECTORY)/floating_point_compare_tb.sv \
	$(FLOATINGPOINTARITHMETIC_HVL_DIRECTORY)/floating_point_divide_tb.sv \
	$(FLOATINGPOINTARITHMETIC_HVL_DIRECTORY)/floating_point_multiply_tb.sv
