# Author: Kyle D. Gilsdorf
MAKEFILE_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
MULTIPLY_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
MULTIPLY_HDL_DIRECTORY := $(abspath $(MULTIPLY_DIRECTORY)/hdl)

ALL_VERILOG_HDL_FILES += \
    $(MULTIPLY_HDL_DIRECTORY)/behavioral_multiply.sv \
    $(MULTIPLY_HDL_DIRECTORY)/array_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/shift_add_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/booth_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/wallace_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/dadda_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/karatsuba_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/multiply.sv