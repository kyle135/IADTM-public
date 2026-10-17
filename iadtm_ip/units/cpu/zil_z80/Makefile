#------------------------------------------------------------------------------
# Z80 CPU local build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY  := $(dir $(CURRENT_MAKEFILE))

UNIT_NAME     := z80
TOP_NAME      := z80
TB_NAME       := z80_tb
LIBRELANE_CLOCK_PORT := i_clk
LIBRELANE_POST_RUN_COMMAND = $(MAKE) z80_sta
LIBRELANE_POST_FULL_COMMAND = if [ -d runs/z80_native ] && find runs/z80_native -type f -name z80.def -print -quit | grep -q .; then $(LIBRELANE_RENDER_PYTHON) tools/render_layout_from_def.py --design-dir "$(CURDIR)" --run-tag "z80_native"; fi

# Include shared tool definitions.
include $(abspath $(MAKEFILE_DIRECTORY)/../../../inc/tools.mk)

# Include Z80-specific file lists
include $(abspath $(MAKEFILE_DIRECTORY)/inc/z80_filelist.mk)

VERILOG_HDL_FILES := $(ALL_VERILOG_HDL_FILES)
VERILOG_HVL_FILES := $(ALL_VERILOG_HVL_FILES)
VERILOG_INCLUDE   := $(ALL_VERILOG_INCLUDE)

.PHONY: help clean iverilog_compile_for_simulation iverilog_all verilator_compile_for_simulation verilator_all sw_ci_gate z80_sta

OPENSTA ?= /NAS/tools/openroad/tools/install/OpenROAD/bin/sta
Z80_STA_LIB ?= $(shell $(LIBRELANE_PYTHON) -c 'import json; print(json.load(open("runs/z80_native/resolved.json"))["LIB"]["*_tt_025C_1v80"][0])')
Z80_STA_CLOCK_PERIOD ?= $(LIBRELANE_CLOCK_PERIOD)

help:
	@echo "Z80 CPU Targets:"
	@echo "  iverilog_compile_for_simulation  - Compile z80_tb with Icarus (shared tools.mk recipe)"
	@echo "  iverilog_all                     - Compile + run z80_tb (shared tools.mk recipe)"
	@echo "  verilator_compile_for_simulation - Compile z80_tb with Verilator (shared tools.mk recipe)"
	@echo "  verilator_all                    - Compile + run z80_tb with Verilator (shared tools.mk recipe)"
	@echo "  sw_ci_gate                       - Run fast software-image CI gate (3 workloads)"
	@echo "  librelane_synth                  - LibreLane synthesis"
	@echo "  librelane                        - Full LibreLane ASIC flow"
	@echo "  z80_sta                          - Pre-layout OpenSTA on the latest mapped netlist"
	@echo "  clean                            - Remove generated build artifacts"
iverilog_all: .iverilog.simulate.timestamp
verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp

sw_ci_gate:
	bash sw/tools/run_sw_ci_gate.sh

z80_sta:
	@Z80_STA_LIB="$(Z80_STA_LIB)" Z80_STA_CLOCK_PERIOD="$(Z80_STA_CLOCK_PERIOD)" $(OPENSTA) -exit tools/z80_sta.tcl > doc/z80_sta.rpt 2>&1

clean:
	-rm -f *.vvp
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -f $(TOP_NAME)_pnr.def
	-rm -f $(TOP_NAME)_pnr.gds
	-rm -f $(TOP_NAME)_pnr.log
	-rm -f $(TOP_NAME)_drc.rpt
	-rm -f $(TOP_NAME).guide
	-rm -rf obj_dir obj_dir_*
