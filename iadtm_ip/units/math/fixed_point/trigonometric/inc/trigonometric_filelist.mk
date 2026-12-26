# Author: Kyle D. Gilsdorf
MAKEFILE_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
TRIGONOMETRIC_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
TRIGONOMETRIC_HDL_DIRECTORY := $(abspath $(TRIGONOMETRIC_DIRECTORY)/hdl)
TRIGONOMETRIC_HVL_DIRECTORY := $(abspath $(TRIGONOMETRIC_DIRECTORY)/hvl)

include $(TRIGONOMETRIC_DIRECTORY)/../add/inc/add_hdl_filelist.mk
include $(TRIGONOMETRIC_DIRECTORY)/../multiply/inc/multiply_hdl_filelist.mk
include $(TRIGONOMETRIC_DIRECTORY)/../divide/inc/divide_hdl_filelist.mk

ALL_VERILOG_INCLUDE += \
    $(TRIGONOMETRIC_DIRECTORY) \
    $(TRIGONOMETRIC_HVL_DIRECTORY)

ALL_VERILOG_HDL_FILES += \
    $(TRIGONOMETRIC_HDL_DIRECTORY)/trigonometric_blocks.sv \
    $(TRIGONOMETRIC_HDL_DIRECTORY)/trigonometric.sv \
    $(abspath $(TRIGONOMETRIC_DIRECTORY)/../fused_multiply_add/hdl)/fused_multiply_add.sv \
    $(TRIGONOMETRIC_HDL_DIRECTORY)/trigonometric_sequential.sv

ALL_VERILOG_HVL_FILES += \
    $(TRIGONOMETRIC_HVL_DIRECTORY)/trigonometric_tb.sv \
    $(TRIGONOMETRIC_HVL_DIRECTORY)/trigonometric_sequential_tb.sv