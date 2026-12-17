# Author: Kyle D. Gilsdorf
SHELL := /bin/bash

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(THIS_MAKEFILE_DIRECTORY)/inc/ddr_arb_filelist.mk

FPGA_SYNTH_TOP := ddr_arb
LIBRELANE_TOP  := $(FPGA_SYNTH_TOP)

DUT   := $(DDR_ARB_HDL_DIRECTORY)/ddr_arb.sv
TB    := $(DDR_ARB_HVL_DIRECTORY)/ddr_arb_tb.sv
BUILD := obj_dir_ddr_arb/Vddr_arb_tb

.PHONY: all verilator_smoke tool-check clean

all: verilator_smoke

tool-check:
	@test -n "$(VERILATOR)" && test -x "$(VERILATOR)" || { echo "Missing verilator" >&2; exit 1; }

verilator_smoke: tool-check
	$(VERILATOR) --binary --timing -sv -Wno-fatal --top-module ddr_arb_tb \
		--Mdir $(dir $(BUILD)) -o $(notdir $(BUILD)) $(DUT) $(TB)
	./$(BUILD)

clean:
	rm -rf obj_dir_ddr_arb build
