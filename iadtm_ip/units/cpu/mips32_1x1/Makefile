# Author: Kyle D. Gilsdorf
SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := cpu
UNIT_NAME := mips32_1x1
TOP_NAME := mips32_1x1

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(THIS_MAKEFILE_DIRECTORY)/inc/mips32_1x1_filelist.mk

TOPS := $(TOP_NAME)
VERILOG_INCLUDE := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(THIS_MAKEFILE_DIRECTORY)/hvl/mips32_1x1_tb.sv
C_FILES :=
TB_NAME := mips32_1x1_tb

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

clean: clean_global

.PHONY: clean verilator_compile_for_simulation verilator_all xilinx_all
