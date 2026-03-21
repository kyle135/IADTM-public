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

include $(abspath $(FIXEDPOINT_DIRECTORY)/Add/inc/Add_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/Compare/inc/Compare_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/CountLeading/inc/CountLeading_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/Divide/inc/Divide_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/Multiply/inc/Multiply_filelist.mk)
include $(abspath $(FIXEDPOINT_DIRECTORY)/ShiftRotate/inc/ShiftRotate_filelist.mk)

#----------------------------------------------------------------------------------------
# Localism
FIXEDPOINT_HDL_DIRECTORY := $(abspath $(FIXEDPOINT_DIRECTORY)/hdl)
FIXEDPOINT_HVL_DIRECTORY := $(abspath $(FIXEDPOINT_DIRECTORY)/hvl)
FIXEDPOINT_INCLUDE       := $(abspath $(FIXEDPOINT_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(FIXEDPOINT_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(FIXEDPOINT_HVL_DIRECTORY)/CModel/FixedPoint.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(FIXEDPOINT_INCLUDE)
ALL_VERILOG_INCLUDE += $(FIXEDPOINT_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
ALL_VERILOG_HDL_FILES += \
	$(FIXEDPOINT_HDL_DIRECTORY)/FixedPointAddSubtract.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/FixedPointCompare.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/FixedPointCountLeadingOnes.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/FixedPointCountLeadingZeros.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/FixedPointMultiply.sv \
    $(FIXEDPOINT_HDL_DIRECTORY)/FixedPointDivide.sv \
	$(FIXEDPOINT_HDL_DIRECTORY)/FixedPointShiftRotate.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
#
# FixedPointAddSubtract — full UVM testbench (custom interface + scoreboard)
#   FIXEDPOINT_ADDSUBTRACT_TOPS := FixedPointAddSubtract_tb
#   ALL_VERILOG_HVL_FILES += \
#       $(FIXEDPOINT_HVL_DIRECTORY)/Interface/src/FixedPointAddSubtractInterface.sv \
#       $(FIXEDPOINT_HVL_DIRECTORY)/FixedPointAddSubtractHDL_pkg.sv \
#       $(FIXEDPOINT_HVL_DIRECTORY)/FixedPointAddSubtract_tb.sv
#
# FixedPointCountLeading — full UVM testbench (dual-DUT CLZ + CLO)
#   FIXEDPOINT_COUNTLEADING_TOPS := FixedPointCountLeading_tb
#   ALL_VERILOG_HVL_FILES += \
#       $(FIXEDPOINT_HVL_DIRECTORY)/Interface/src/FixedPointCountLeadingInterface.sv \
#       $(FIXEDPOINT_HVL_DIRECTORY)/FixedPointCountLeadingHDL_pkg.sv \
#       $(FIXEDPOINT_HVL_DIRECTORY)/FixedPointCountLeading_tb.sv
#
# FixedPointCompare — pass-through wrapper TB (reuses CompareHDL_pkg)
#   FIXEDPOINT_COMPARE_TOPS := FixedPointCompare_tb
#   ALL_VERILOG_HVL_FILES += $(FIXEDPOINT_HVL_DIRECTORY)/FixedPointCompare_tb.sv
#
# FixedPointDivide — pass-through wrapper TB (reuses DivideHDL_pkg)
#   FIXEDPOINT_DIVIDE_TOPS := FixedPointDivide_tb
#   ALL_VERILOG_HVL_FILES += $(FIXEDPOINT_HVL_DIRECTORY)/FixedPointDivide_tb.sv
#
# FixedPointMultiply — pass-through wrapper TB (reuses MultiplyHDL_pkg)
#   FIXEDPOINT_MULTIPLY_TOPS := FixedPointMultiply_tb
#   ALL_VERILOG_HVL_FILES += $(FIXEDPOINT_HVL_DIRECTORY)/FixedPointMultiply_tb.sv
#
# FixedPointShiftRotate — pass-through wrapper TB (reuses ShiftRotateHDL_pkg)
#   FIXEDPOINT_SHIFTROTATE_TOPS := FixedPointShiftRotate_tb
#   ALL_VERILOG_HVL_FILES += $(FIXEDPOINT_HVL_DIRECTORY)/FixedPointShiftRotate_tb.sv
#
ALL_VERILOG_HVL_FILES +=
