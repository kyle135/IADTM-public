SHELL := /bin/bash

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(THIS_MAKEFILE_DIRECTORY)/inc/ddr_arb_filelist.mk

FPGA_SYNTH_TOP := ddr_arb

DUT   := $(DDR_ARB_HDL_DIRECTORY)/ddr_arb.sv
TB    := $(DDR_ARB_HVL_DIRECTORY)/ddr_arb_tb.sv
BUILD := build/ddr_arb_tb

.PHONY: all iverilog_smoke tool-check clean

all: iverilog_smoke

tool-check:
	@test -n "$(IVERILOG)" && test -x "$(IVERILOG)" || { echo "Missing iverilog" >&2; exit 1; }
	@test -n "$(VVP)" && test -x "$(VVP)" || { echo "Missing vvp" >&2; exit 1; }

iverilog_smoke: tool-check
	mkdir -p build
	$(IVERILOG) -g2012 -s ddr_arb_tb -o $(BUILD) $(DUT) $(TB)
	$(VVP) $(BUILD)

clean:
	rm -rf build
