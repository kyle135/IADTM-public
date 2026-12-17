# Author: Kyle D. Gilsdorf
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
TOPS              := $(TOP_NAME)

.PHONY: help clean verilator_compile_for_simulation verilator_all isa_check zex_check sw_ci_gate sw_regression z80_sta

OPENSTA ?= /NAS/tools/openroad/tools/install/OpenROAD/bin/sta
Z80_STA_LIB ?= $(shell $(LIBRELANE_PYTHON) -c 'import json; print(json.load(open("runs/z80_native/resolved.json"))["LIB"]["*_tt_025C_1v80"][0])')
Z80_STA_CLOCK_PERIOD ?= $(LIBRELANE_CLOCK_PERIOD)

help:
	@echo "Z80 CPU Targets:"
	@echo "  verilator_compile_for_simulation - Compile z80_tb with Verilator (shared tools.mk recipe)"
	@echo "  verilator_all                    - Compile + run z80_tb with Verilator (shared tools.mk recipe)"
	@echo "  isa_check                        - Run z80_isa_tb at CE_DIV 1 and 6 (documented instruction families)"
	@echo "  tstate_check                     - Check 110 cases' T-state totals and bus-cycle starts against UM0080 at CE_DIV 1 and 6"
	@echo "  zex_check ZEX_IMAGE=<path>       - Run a CP/M instruction exerciser such as ZEXDOC (slow)"
	@echo "  sw_ci_gate                       - Run fast software-image CI gate (3 workloads)"
	@echo "  sw_regression                    - Run the software-image regression (4 workloads)"
	@echo "  librelane_synth                  - LibreLane synthesis"
	@echo "  librelane                        - Full LibreLane ASIC flow"
	@echo "  z80_sta                          - Pre-layout OpenSTA on the latest mapped netlist"
	@echo "  clean                            - Remove generated build artifacts"
verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp

# $(call z80_isa_run,<CE_DIV>,<WAIT_MAX>) builds and runs z80_isa_tb with that clock-enable
# divider and up to WAIT_MAX random wait states a bus cycle (0: none).
define z80_isa_run
	$(VERILATOR) --binary --sv --timing -Wno-fatal -Wno-lint --top-module z80_isa_tb \
	    -GCE_DIV=$(1) -GWAIT_MAX=$(2) --Mdir obj_dir_isa_$(1)_$(2) -o sim $(VERILOG_HDL_FILES) hvl/z80_isa_tb.sv
	obj_dir_isa_$(1)_$(2)/sim
endef

isa_check:
	$(call z80_isa_run,1,0)
	$(call z80_isa_run,6,0)
	$(call z80_isa_run,1,6)
	$(call z80_isa_run,6,6)

# Counts M1-to-M1 T-states of 105 instructions, interrupt responses and five IM 0 instructions against the Z80
# CPU User Manual (UM0080), at CE_DIV 1 and 6.
define z80_tstate_run
	$(VERILATOR) --binary --sv --timing -Wno-fatal -Wno-lint --top-module z80_tstate_tb \
	    -GCE_DIV=$(1) --Mdir obj_dir_tstate_$(1) -o sim $(VERILOG_HDL_FILES) hvl/z80_tstate_tb.sv
	obj_dir_tstate_$(1)/sim | tee obj_dir_tstate_$(1)/z80_tstate.log
	grep -q "All tests PASSED" obj_dir_tstate_$(1)/z80_tstate.log
endef

tstate_check:
	$(call z80_tstate_run,1)
	$(call z80_tstate_run,6)

# Runs a CP/M exerciser such as ZEXDOC, which is not in this repository:
#   make zex_check ZEX_IMAGE=<path to zexdoc.com>
# It takes billions of cycles. A failing test prints ERROR, which fails this target.
zex_check:
	@test -f "$(ZEX_IMAGE)" || { echo "Set ZEX_IMAGE to a CP/M .COM image"; exit 1; }
	$(VERILATOR) --binary --sv --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-lint --top-module z80_zex_tb \
	    --Mdir obj_dir_zex -o sim $(VERILOG_HDL_FILES) hvl/z80_zex_tb.sv
	obj_dir_zex/sim +IMAGE=$(ZEX_IMAGE) | tee z80_zex.log
	! grep -q ERROR z80_zex.log

sw_ci_gate:
	bash sw/tools/run_sw_ci_gate.sh

sw_regression:
	bash sw/tools/run_sw_regression.sh

z80_sta:
	@Z80_STA_LIB="$(Z80_STA_LIB)" Z80_STA_CLOCK_PERIOD="$(Z80_STA_CLOCK_PERIOD)" $(OPENSTA) -exit tools/z80_sta.tcl > doc/z80_sta.rpt 2>&1

clean:
	-rm -rf obj_dir_*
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
