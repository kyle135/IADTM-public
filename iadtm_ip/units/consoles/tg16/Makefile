# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# TG16 console unit — standalone lint/build/sim flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := consoles
UNIT_NAME := tg16
TOP_NAME  := tg16
VERILATOR_USE_UVM := 0
# The board top tg16 instantiates Altera's altpll; LibreLane prepares the system below it
LIBRELANE_TOP := tg16_system
# yosys-slang cannot inline the t_dat inout connection (yosys-slang issue #143)
LIBRELANE_SLANG_OPTS := --best-effort-hierarchy

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/tg16_filelist.mk)

TOPS := $(sort $(TG16_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

.PHONY: help sim verilator_compile_for_simulation verilator_all clean

help:
	@echo "Targets:"
	@echo "  sim / verilator_all  - Compile + run all testbenches:"
	@echo "                         $(TG16_TOPS)"
	@echo "  clean                - Remove generated build artifacts"
	@echo ""
	@echo "For a single testbench: make verilator_all TOPS=tg16_vdc"
	@echo ""
	@echo "For a board build (ZedBoard, Vivado):"
	@echo "  cd ../../../../iadtm_fpga/xilinx/zedboard_xc7z020/tg16 && make bit TG16_ROM=<game.pce>"

sim: verilator_all

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -f *_verilator_lint.log
	-rm -rf obj_dir obj_dir_*
	-rm -f *.vcd
