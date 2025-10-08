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
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(FIXEDPOINT_HVL_DIRECTORY)/CModel/FixedPoint.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(FIXEDPOINT_INCLUDE)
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
ALL_VERILOG_HVL_FILES +=
