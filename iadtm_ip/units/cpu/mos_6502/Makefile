#------------------------------------------------------------------------------
# MOS 6502 build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME      := cpu
UNIT_NAME    := mos_6502
TOP_NAME     := mos_6502
LIBRELANE_CLOCK_PORT := i_clk
LIBRELANE_POST_RUN_COMMAND = $(MAKE) mos6502_sta
LIBRELANE_POST_FULL_COMMAND = if [ -d runs/mos_6502_native ] && find runs/mos_6502_native -type f -name mos_6502.def -print -quit | grep -q .; then $(LIBRELANE_RENDER_PYTHON) tools/render_layout_from_def.py --design-dir "$(CURDIR)" --run-tag "mos_6502_native"; fi

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/mos_6502_filelist.mk)

TOPS := $(sort $(MOS_6502_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

.PHONY: help clean compile_sw iverilog_syntax_hdl iverilog_null_compile iverilog_all verilator_compile_for_simulation verilator_all xilinx_all questa_all mos6502_sta

OPENSTA ?= /NAS/tools/openroad/tools/install/OpenROAD/bin/sta
MOS6502_STA_LIB ?= $(shell $(LIBRELANE_PYTHON) -c 'import json; print(json.load(open("runs/mos_6502_native/resolved.json"))["LIB"]["*_tt_025C_1v80"][0])')
MOS6502_STA_CLOCK_PERIOD ?= $(LIBRELANE_CLOCK_PERIOD)

help:
	@echo "Targets:"
	@echo "  compile_sw                        - Build ROM/software artifacts in sw/"
	@echo "  iverilog_syntax_hdl               - HDL-only syntax check (shared tools.mk recipe)"
	@echo "  iverilog_null_compile             - Alias for HDL-only syntax check"
	@echo "  iverilog_compile_for_simulation   - Compile mos_6502_tb with Icarus (shared tools.mk recipe)"
	@echo "  iverilog_all                      - Compile + run mos_6502_tb (shared tools.mk recipe)"
	@echo "  verilator_compile_for_simulation  - Compile mos_6502_tb with Verilator (shared tools.mk recipe)"
	@echo "  verilator_all                     - Compile + run mos_6502_tb with Verilator (shared tools.mk recipe)"
	@echo "  librelane_synth                   - LibreLane synthesis (shared tools.mk recipe)"
	@echo "  librelane                         - Full LibreLane ASIC flow"
	@echo "  mos6502_sta                       - Pre-layout OpenSTA on the latest mapped netlist"
	@echo "  clean                             - Remove generated build artifacts"

compile_sw:
	$(MAKE) -C sw rom

iverilog_syntax_hdl: .iverilog.lint.timestamp
iverilog_null_compile: iverilog_syntax_hdl
iverilog_all: .iverilog.simulate.timestamp
verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

mos6502_sta:
	@MOS6502_STA_LIB="$(MOS6502_STA_LIB)" MOS6502_STA_CLOCK_PERIOD="$(MOS6502_STA_CLOCK_PERIOD)" $(OPENSTA) -exit tools/mos_6502_sta.tcl > doc/mos_6502_sta.rpt 2>&1

clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f *.simv *.simv.daidir ucli.key vc_hdrs.h novas.* verdiLog
	-rm -rf obj_dir obj_dir_*
	$(MAKE) -C sw clean
