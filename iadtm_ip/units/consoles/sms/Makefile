# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# SMS console unit — standalone lint/build/sim flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := consoles
UNIT_NAME := sms
TOP_NAME  := sms
VERILATOR_USE_UVM := 0

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/sms_filelist.mk)

TOPS := $(sort $(SMS_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

.PHONY: help sim verilator_compile_for_simulation verilator_all clean

help:
	@echo "Targets:"
	@echo "  sim / verilator_all  - Compile + run: $(SMS_TOPS)"
	@echo "  clean                - Remove generated build artifacts"
	@echo ""
	@echo "sms_fpga_top_tb runs with no cartridge preloaded (ROM_HEX default)."
	@echo "For board synthesis or ROM-preloaded regression checks (ball_bounce_*,"
	@echo "verilator_check_*), use the board Makefile, e.g.:"
	@echo "  cd ../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sms && make help"

sim: verilator_all

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -f *_verilator_lint.log
	-rm -rf obj_dir obj_dir_*
	-rm -f *.vcd
