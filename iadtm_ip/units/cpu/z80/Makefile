#------------------------------------------------------------------------------
# Z80 CPU local build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY  := $(dir $(CURRENT_MAKEFILE))

UNIT_NAME     := z80
TOP_NAME      := z80
TB_NAME       := z80_tb

# Z80-specific ORFS configuration (set BEFORE including tools.mk)
ORFS_FRONTEND := slang

# Include shared tool definitions (YOSYS, OPENROAD, OPENSTA, ORFS_*, etc.)
include $(abspath $(MAKEFILE_DIRECTORY)/../../../inc/tools.mk)

# Include Z80-specific file lists
include $(abspath $(MAKEFILE_DIRECTORY)/inc/z80_filelist.mk)

VERILOG_HDL_FILES := $(ALL_VERILOG_HDL_FILES)
VERILOG_HVL_FILES := $(ALL_VERILOG_HVL_FILES)
VERILOG_INCLUDE   := $(ALL_VERILOG_INCLUDE)

.PHONY: help clean iverilog_compile_for_simulation iverilog_all verilator_compile_for_simulation verilator_all sw_ci_gate

help:
	@echo "Z80 CPU Targets:"
	@echo "  iverilog_compile_for_simulation  - Compile z80_tb with Icarus (shared tools.mk recipe)"
	@echo "  iverilog_all                     - Compile + run z80_tb (shared tools.mk recipe)"
	@echo "  verilator_compile_for_simulation - Compile z80_tb with Verilator (shared tools.mk recipe)"
	@echo "  verilator_all                    - Compile + run z80_tb with Verilator (shared tools.mk recipe)"
	@echo "  sw_ci_gate                       - Run fast software-image CI gate (3 workloads)"
	@echo "  (shared tools.mk recipes: orfs_synth, orfs_pnr, orfs_sta, orfs_layout, orfs_gds, klayout_view, orfs_archive)"
	@echo "  clean                            - Remove generated build artifacts"
iverilog_all: .iverilog.simulate.timestamp
verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp

sw_ci_gate:
	bash sw/tools/run_sw_ci_gate.sh

clean:
	-rm -f *.vvp
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -f $(TOP_NAME)_orfs_netlist.v
	-rm -f $(TOP_NAME)_orfs.json
	-rm -f $(TOP_NAME)_orfs_synth.log
	-rm -f $(TOP_NAME)_orfs_sta.tcl
	-rm -f $(TOP_NAME)_orfs_sta.log
	-rm -f $(TOP_NAME)_pnr.def
	-rm -f $(TOP_NAME)_pnr.gds
	-rm -f $(TOP_NAME)_pnr.log
	-rm -f $(TOP_NAME)_drc.rpt
	-rm -f $(TOP_NAME).guide
	-rm -rf obj_dir obj_dir_*
