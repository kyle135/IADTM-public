#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  Sega 32X (README.md): the benches and the fit trial.
#
#   make verilator_all     Assemble the test cartridges, build and run every bench
#   make questa_all        The same with Questa
#   make s32x_fit          md_zed_core, two hit_sh2 and the frame buffers, placed and
#                          routed out of context on the XC7Z020 (syn/s32x_fit.sv)
#   make s32x_fit_clk      The same with the SH-2s on their own 23.011 MHz clock
#   make s32x_fit_md       The same flow with md_zed_core alone: the baseline
#   make s32x_fit_lint     Verilator lint of the trial
#
# XILINX_IMPL_EXPLORE=1 takes the harder directives (iadtm_ip/tools/run_xilinx_impl.tcl).
#------------------------------------------------------------------------------
SHELL          := /bin/bash
S32X_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IP_ROOT        := $(abspath $(S32X_DIRECTORY)/../../..)
ZED_ROOT       := $(abspath $(IP_ROOT)/../iadtm_fpga/xilinx/zedboard_xc7z020)
MD_ZED         := $(ZED_ROOT)/md

IP_NAME   := consoles
UNIT_NAME := s32x
TOP_NAME  := s32x_md_map
VERILATOR_USE_UVM := 0

include $(IP_ROOT)/inc/tools.mk
include $(S32X_DIRECTORY)/inc/s32x_filelist.mk
.DEFAULT_GOAL := help

TOPS := $(S32X_TOPS)
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE) $(S32X_DIRECTORY)/hvl)
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES) $(S32X_HDL))
VERILOG_HVL_FILES := $(S32X_HVL)

# Test cartridges: sw/<name>.s with mot_68000's vasm, into $readmemh words; their Z80
# programs with the Mega Drive's assembler.
PYTHON    ?= python3
S32X_VASM ?= $(MOT_68000_DIRECTORY)/sw/bin/vasm
S32X_SW   := sw/out/s32x_gate1.hex

sw/out/%_z80.bin: sw/%_z80.asm
	@mkdir -p sw/out
	$(PYTHON) $(MD_DIRECTORY)/sw/z80asm.py $< $@ sw/out/$*_z80.lst
sw/out/s32x_gate1.hex: sw/out/s32x_gate1_z80.bin
sw/out/%.hex: sw/%.s $(S32X_VASM)
	@mkdir -p sw/out
	$(S32X_VASM) -Fbin -m68000 -no-opt -quiet -L sw/out/$*.lst -o sw/out/$*.bin $<
	$(PYTHON) $(MOT_68000_DIRECTORY)/sw/mkhex.py sw/out/$*.bin $@

.verilator.compile.timestamp .questa.comp_sv.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(S32X_DIRECTORY)/hvl/s32x_map_ref.svh
.verilator.simulate.timestamp .questa.simulate.timestamp: $(S32X_SW)
verilator_all: .verilator.simulate.timestamp
questa_all: .questa.simulate.timestamp

FIT_PART  := xc7z020clg484-1
FIT_TAG   ?=

.PHONY: help verilator_all questa_all s32x_fit s32x_fit_clk s32x_fit_md s32x_fit_lint clean

help:
	@sed -n '/^#   make/,/^#---/p' $(S32X_DIRECTORY)/Makefile | grep -v '^#--' | sed 's/^# *//'

# $(1) run directory, $(2) constraint files, $(3) extra defines
define fit_run
	@test -x "$(XILINX_SYNTH_VIVADO)" || { echo "$@: Vivado not found" >&2; exit 1; }
	mkdir -p $(1)
	printf '%s\n' $(FIT_HDL) > $(1)/sources.f
	printf '%s\n' $(ALL_VERILOG_INCLUDE) > $(1)/includes.f
	cat $(2) > $(1)/s32x_fit.xdc
	cd $(1) && XILINX_IMPL_OOC=1 $(XILINX_SYNTH_VIVADO) -mode batch -nojournal -notrace \
	    -log s32x_fit.log -source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
	    -tclargs s32x_fit $(FIT_PART) sources.f includes.f s32x_fit.xdc XILINX_VIVADO $(3) > run.out
	@grep -E "^\| (Slice LUTs|Slice Registers|Slice  |DSPs|Block RAM Tile)" $(1)/s32x_fit_utilization.rpt
	@cat $(1)/s32x_fit_impl_summary.txt
endef

s32x_fit:
	$(call fit_run,obj_s32x_fit$(FIT_TAG),syn/s32x_fit.xdc syn/s32x_fit_sh2.xdc,)

s32x_fit_clk:
	$(call fit_run,obj_s32x_fit_clk$(FIT_TAG),syn/s32x_fit.xdc syn/s32x_fit_clk.xdc,SH2_CLK)

s32x_fit_md:
	$(call fit_run,obj_s32x_fit_md$(FIT_TAG),syn/s32x_fit.xdc,MD_ONLY)

s32x_fit_lint:
	mkdir -p obj_s32x_fit_lint
	printf 'module BUFG (input wire I, output wire O); assign O = I; endmodule\n' > obj_s32x_fit_lint/bufg_stub.v
	$(VERILATOR) --lint-only --sv --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	    --top-module s32x_fit $(addprefix -I,$(ALL_VERILOG_INCLUDE)) obj_s32x_fit_lint/bufg_stub.v $(FIT_HDL)

clean:
	rm -rf obj_s32x_fit* obj_dir* sw/out consoles_s32x_work
	rm -f .*.timestamp .questa_*.f modelsim.ini transcript *_verilator_*.log consoles_*_vsim.log
