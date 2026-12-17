# Author: Kyle D. Gilsdorf
#########################################################################################
# floating_point_filelist.mk — Top-level file list for the floating_point IP.
# Includes all four sub-unit filelists and the top-level integration wrappers.
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate this makefile.
#----------------------------------------------------------------------------------------
export CURRENT_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY         := $(dir $(CURRENT_MAKEFILE))
export FLOATING_POINT_DIRECTORY   := $(abspath $(MAKEFILE_DIRECTORY)/..)
export FLOATING_POINT_HDL_DIRECTORY := $(abspath $(FLOATING_POINT_DIRECTORY)/hdl)
export FLOATING_POINT_HVL_DIRECTORY := $(abspath $(FLOATING_POINT_DIRECTORY)/hvl)

FLOATING_POINT_TOPS := \
    add_subtract \
    compare \
    multiply \
    divide

#----------------------------------------------------------------------------------------
# fixed_point primitives that the floating_point cores instantiate
# (fixed_point_add_subtract, fixed_point_compare, fixed_point_shift_rotate,
# fixed_point_count_leading_zeros, ...) — pull them in first so they exist
# in the work library before the FP sub-units that bind them.
include $(IADTM_IP_DIRECTORY)/units/math/fixed_point/inc/fixed_point_filelist.mk
#----------------------------------------------------------------------------------------
# Include sub-unit filelists
include $(FLOATING_POINT_DIRECTORY)/add_subtract/inc/add_subtract_filelist.mk
include $(FLOATING_POINT_DIRECTORY)/compare/inc/compare_filelist.mk
include $(FLOATING_POINT_DIRECTORY)/multiply/inc/multiply_filelist.mk
include $(FLOATING_POINT_DIRECTORY)/divide/inc/divide_filelist.mk

#----------------------------------------------------------------------------------------
# Top-level integration wrapper HDL files
ALL_VERILOG_HDL_FILES += \
    $(FLOATING_POINT_HDL_DIRECTORY)/floating_point_hdl_pkg.sv \
    $(FLOATING_POINT_HDL_DIRECTORY)/floating_point.sv
#----------------------------------------------------------------------------------------
# Top-level HVL files
ALL_VERILOG_HVL_FILES += \
    $(FLOATING_POINT_HVL_DIRECTORY)/floating_point_hvl_pkg.sv \
    $(FLOATING_POINT_HVL_DIRECTORY)/floating_point_tb.sv
