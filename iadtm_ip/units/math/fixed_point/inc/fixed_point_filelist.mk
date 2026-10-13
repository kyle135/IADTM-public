#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
#------------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
FIXEDPOINT_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

include $(abspath $(FIXEDPOINT_DIRECTORY)/add/inc/add_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/compare/inc/compare_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/count_leading/inc/count_leading_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/cordic/inc/cordic_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/divide/inc/divide_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/exponentiate/inc/exponentiate_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/fused_multiply_add/inc/fused_multiply_add_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/multiply/inc/multiply_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/shift_rotate/inc/shift_rotate_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/trigonometric/inc/trigonometric_filelist.mk)

#----------------------------------------------------------------------------------------
# Localism
FIXEDPOINT_HDL_DIRECTORY := $(abspath $(FIXEDPOINT_DIRECTORY)/hdl)
FIXEDPOINT_HVL_DIRECTORY := $(abspath $(FIXEDPOINT_DIRECTORY)/hvl)
FIXEDPOINT_INCLUDE       := $(abspath $(FIXEDPOINT_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(FIXEDPOINT_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(FIXEDPOINT_HVL_DIRECTORY)/c_model/fixed_point.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(FIXEDPOINT_INCLUDE)
ALL_VERILOG_INCLUDE += $(FIXEDPOINT_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_alu.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_add_subtract.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_compare.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_count_leading_ones.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_count_leading_zeros.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_exponentiate.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_multiply.sv \
    $(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_divide.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_shift_rotate.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/fixed_point_trigonometric.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
#
# fixed_point_add_subtract — full UVM testbench (custom interface + scoreboard)
FIXEDPOINT_ADDSUBTRACT_TOPS := fixed_point_add_subtract_tb
ALL_VERILOG_HVL_FILES += \
    $(FIXEDPOINT_HVL_DIRECTORY)/interface/src/fixed_point_add_subtract_interface.sv \
    $(FIXEDPOINT_HVL_DIRECTORY)/fixed_point_add_subtract_hdl_pkg.sv \
    $(FIXEDPOINT_HVL_DIRECTORY)/fixed_point_add_subtract_tb.sv
#
# FixedPointCountLeading — full UVM testbench (dual-DUT CLZ + CLO)
#   FIXEDPOINT_COUNTLEADING_TOPS := fixed_point_count_leading_tb
#   ALL_VERILOG_HVL_FILES += \
#       $(FIXEDPOINT_HVL_DIRECTORY)/interface/src/fixed_point_count_leading_interface.sv \
#       $(FIXEDPOINT_HVL_DIRECTORY)/fixed_point_count_leading_hdl_pkg.sv \
#       $(FIXEDPOINT_HVL_DIRECTORY)/fixed_point_count_leading_tb.sv
#
# fixed_point_compare — pass-through wrapper TB (reuses compare_hdl_pkg)
#   FIXEDPOINT_COMPARE_TOPS := fixed_point_compare_tb
#   ALL_VERILOG_HVL_FILES += $(FIXEDPOINT_HVL_DIRECTORY)/fixed_point_compare_tb.sv
#
# fixed_point_divide — pass-through wrapper TB (reuses divide_hdl_pkg)
#   FIXEDPOINT_DIVIDE_TOPS := fixed_point_divide_tb
#   ALL_VERILOG_HVL_FILES += $(FIXEDPOINT_HVL_DIRECTORY)/fixed_point_divide_tb.sv
#
# fixed_point_multiply — pass-through wrapper TB (reuses multiply_hdl_pkg)
#   FIXEDPOINT_MULTIPLY_TOPS := fixed_point_multiply_tb
#   ALL_VERILOG_HVL_FILES += $(FIXEDPOINT_HVL_DIRECTORY)/fixed_point_multiply_tb.sv
#
# fixed_point_shift_rotate — pass-through wrapper TB (reuses shift_rotate_hdl_pkg)
#   FIXEDPOINT_SHIFTROTATE_TOPS := fixed_point_shift_rotate_tb
#   ALL_VERILOG_HVL_FILES += $(FIXEDPOINT_HVL_DIRECTORY)/fixed_point_shift_rotate_tb.sv
#
ALL_VERILOG_HVL_FILES +=
