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

IVERILOG_OUT := $(TB_NAME).vvp
VERILATOR_OUT_DIR := obj_dir
VERILATOR_BIN_OUT := $(VERILATOR_OUT_DIR)/V$(TB_NAME)
VERILATOR_INC_FLAGS := $(addprefix -I,$(VERILOG_INCLUDE))
VERILATOR_BIN := $(shell command -v verilator 2>/dev/null)
VERILATOR_HAS_BINARY := $(shell [ -n "$(VERILATOR_BIN)" ] && $(VERILATOR_BIN) --help 2>&1 | grep -q -- --binary && echo 1 || echo 0)

.PHONY: help clean iverilog_compile_for_simulation iverilog_all verilator_compile_for_simulation verilator_all sw_ci_gate orfs_synth sta_openroad pnr_openroad orfs_gds klayout_view orfs_archive

help:
	@echo "Z80 CPU Targets:"
	@echo "  iverilog_compile_for_simulation  - Compile z80_tb with Icarus"
	@echo "  iverilog_all                     - Compile + run z80_tb"
	@echo "  verilator_compile_for_simulation - Compile z80_tb with Verilator"
	@echo "  verilator_all                    - Compile + run z80_tb with Verilator"
	@echo "  sw_ci_gate                       - Run fast software-image CI gate (3 workloads)"
	@echo "  orfs_synth                       - ORFS-backed Yosys synthesis (shared from tools.mk)"
	@echo "  sta_openroad                     - OpenSTA timing on synthesized netlist (shared)"
	@echo "  pnr_openroad                     - Full place-and-route (generates DEF)"
	@echo "  orfs_gds                         - Convert placed DEF → GDS via KLayout def2stream"
	@echo "  klayout_view                     - Open GDS in KLayout with sky130hd layer colors"
	@echo "  orfs_archive                     - Snapshot full ORFS install to /NAS/tools/archives/"
	@echo "  clean                            - Remove generated build artifacts"

iverilog_compile_for_simulation:
	iverilog -g2012 -o $(IVERILOG_OUT) $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)

iverilog_all: iverilog_compile_for_simulation
	vvp $(IVERILOG_OUT)

verilator_compile_for_simulation:
	@if [ -z "$(VERILATOR_BIN)" ]; then \
		echo "[verilator] ERROR: verilator not found in PATH" 1>&2; \
		exit 1; \
	fi
	@if [ "$(VERILATOR_HAS_BINARY)" = "1" ]; then \
		$(VERILATOR_BIN) --binary --sv --timing --top-module $(TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(VERILATOR_INC_FLAGS) $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES); \
	else \
		echo "[verilator] INFO: this Verilator does not support --binary; running HDL lint-only compatibility mode"; \
		$(VERILATOR_BIN) --sv --lint-only --top-module $(TOP_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(VERILATOR_INC_FLAGS) $(VERILOG_HDL_FILES); \
	fi

verilator_all: verilator_compile_for_simulation
	@if [ "$(VERILATOR_HAS_BINARY)" = "1" ]; then \
		$(VERILATOR_BIN_OUT); \
	else \
		echo "[verilator] INFO: run skipped (no --binary support in this Verilator version)"; \
	fi

sw_ci_gate:
	bash sw/tools/run_sw_ci_gate.sh

pnr_openroad: orfs_synth
	@if [ ! -f "$(OPENROAD)" ]; then \
		echo "[pnr_openroad] ERROR: OpenROAD not found at $(OPENROAD)" 1>&2; \
		exit 1; \
	fi
	@echo "[pnr_openroad] Starting place-and-route flow..."
	@echo "[pnr_openroad] Die size: 150 µm × 150 µm (22,500 µm²)"
	@echo "[pnr_openroad] Core area: 140 µm × 140 µm (19,600 µm²)"
	@echo "[pnr_openroad] This may take 2-5 minutes..."
	$(ORFS_RUNTIME_ENV) $(OPENROAD) < $(TOP_NAME)_pnr.tcl > $(TOP_NAME)_pnr.log 2>&1 || \
		(echo "[pnr_openroad] ERROR: P&R failed. Check $(TOP_NAME)_pnr.log" 1>&2; exit 1)
	@echo "[pnr_openroad] SUCCESS! Generated:"
	@echo "  - $(TOP_NAME)_pnr.def  (circuit definition)"
	@echo "  - $(TOP_NAME)_pnr.gds  (mask geometry)"
	@echo "  - $(TOP_NAME)_drc.rpt  (DRC report)"
	@echo ""
	@echo "To visualize the layout:"
	@echo "  klayout $(TOP_NAME)_pnr.gds &"

clean:
	-rm -f $(IVERILOG_OUT)
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -f $(TOP_NAME)_orfs_netlist.v
	-rm -f $(TOP_NAME)_orfs.json
	-rm -f $(TOP_NAME)_orfs_synth.log
	-rm -f $(TOP_NAME)_sta_openroad.tcl
	-rm -f $(TOP_NAME)_sta_openroad.log
	-rm -f $(TOP_NAME)_pnr.def
	-rm -f $(TOP_NAME)_pnr.gds
	-rm -f $(TOP_NAME)_pnr.log
	-rm -f $(TOP_NAME)_drc.rpt
	-rm -f $(TOP_NAME).guide
	-rm -rf $(VERILATOR_OUT_DIR)
