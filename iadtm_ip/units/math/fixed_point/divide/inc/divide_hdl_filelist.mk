MAKEFILE_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
DIVIDE_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
DIVIDE_HDL_DIRECTORY := $(abspath $(DIVIDE_DIRECTORY)/hdl)

ALL_VERILOG_HDL_FILES += \
    $(DIVIDE_HDL_DIRECTORY)/divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/restoring_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/non_restoring_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/radix4_srt_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/newton_raphson_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/goldschmidt_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/digit_recurrence_divide.sv