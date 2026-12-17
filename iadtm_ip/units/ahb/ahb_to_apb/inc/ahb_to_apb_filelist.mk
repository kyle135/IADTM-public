# Author: Kyle D. Gilsdorf
MAKEFILE_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
AHB_TO_APB_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
AHB_TO_APB_HDL_DIRECTORY := $(abspath $(AHB_TO_APB_DIRECTORY)/hdl)
AHB_TO_APB_HVL_DIRECTORY := $(abspath $(AHB_TO_APB_DIRECTORY)/hvl)
AHB_TO_APB_INCLUDE := $(abspath $(AHB_TO_APB_DIRECTORY)/inc)

ALL_VERILOG_INCLUDE += $(AHB_TO_APB_INCLUDE)

ALL_VERILOG_HDL_FILES += $(AHB_TO_APB_HDL_DIRECTORY)/ahb_to_apb.sv

# The bench puts the bridge behind ahb_decoder next to a second AHB slave
ALL_VERILOG_HVL_FILES += $(abspath $(AHB_TO_APB_DIRECTORY)/../ahb_decoder/hdl/ahb_decoder.sv)
ALL_VERILOG_HVL_FILES += $(AHB_TO_APB_HVL_DIRECTORY)/ahb_to_apb_tb.sv
