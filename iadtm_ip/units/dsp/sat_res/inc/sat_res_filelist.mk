# Author: Kyle D. Gilsdorf
MAKEFILE_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
SAT_RES_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
SAT_RES_HDL_DIRECTORY := $(abspath $(SAT_RES_DIRECTORY)/hdl)
SAT_RES_HVL_DIRECTORY := $(abspath $(SAT_RES_DIRECTORY)/hvl)
SAT_RES_INCLUDE := $(abspath $(SAT_RES_DIRECTORY)/inc)

# sat_res.svh (the sat_resize functions) is included by sat_res.sv, not compiled on its own
ALL_VERILOG_INCLUDE += $(SAT_RES_INCLUDE)

ALL_VERILOG_HDL_FILES += $(SAT_RES_HDL_DIRECTORY)/sat_res.sv

ALL_VERILOG_HVL_FILES += $(SAT_RES_HVL_DIRECTORY)/sat_res_tb.sv
