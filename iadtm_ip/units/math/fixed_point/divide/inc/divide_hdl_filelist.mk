# Author: Kyle D. Gilsdorf
MAKEFILE_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
DIVIDE_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
DIVIDE_HDL_DIRECTORY := $(abspath $(DIVIDE_DIRECTORY)/hdl)

# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
    $(DIVIDE_HDL_DIRECTORY)/divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/restoring_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/non_restoring_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/radix4_srt_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/newton_raphson_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/goldschmidt_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/digit_recurrence_divide.sv
