#=======================================================================================
#  Copyright (c) 2026 It's All Digital to Me
#  File:    iadtm_asic/IADTM_1000/Makefile
#  Purpose: ASIC build entry point — Yosys synthesis for asic_top (sky130 target)
#
#  Targets:
#    synthesize_design  — Yosys generic synthesis → JSON + netlist (default)
#    clean              — Remove all generated outputs in syn/out/
#    help               — Print target summary
#
#  Prerequisites:
#    yosys must be on PATH.  Check with: which yosys
#    iverilog (optional) for quick elaboration check.
#
#  Paths:
#    IADTM_IP    — relative path to iadtm_ip (RTL sub-units)
#=======================================================================================

#---------------------------------------------------------------------------------------
# Tools — override on command line if not on PATH
#---------------------------------------------------------------------------------------
YOSYS     ?= $(shell which yosys)
IVERILOG  ?= $(shell which iverilog)

#---------------------------------------------------------------------------------------
# Design identity
#---------------------------------------------------------------------------------------
TOP        := asic_top

#---------------------------------------------------------------------------------------
# Repository paths (relative to this Makefile)
#---------------------------------------------------------------------------------------
IADTM_IP := ../../iadtm_ip

#---------------------------------------------------------------------------------------
# Source manifest
#
# The manifest is intentionally explicit. Recursive find-based discovery pulled
# unrelated CPUs, both boot_rom_ahb implementations, and the real cache module
# alongside its synthesis black box.
#---------------------------------------------------------------------------------------
VERILOG_INCLUDE :=

include syn/sources.mk

#---------------------------------------------------------------------------------------
# Date/time macros passed to Yosys (used by axim_uart_registers.sv include)
#---------------------------------------------------------------------------------------
YEAR   := $(shell date +%Y)
MONTH  := $(shell date +%-m)
DAY    := $(shell date +%-d)
HOUR   := $(shell date +%-H)
MINUTE := $(shell date +%-M)
SECOND := $(shell date +%-S)

YOSYS_DEFINES := \
    YEAR=$(YEAR) MONTH=$(MONTH) DAY=$(DAY) \
    HOUR=$(HOUR) MINUTE=$(MINUTE) SECOND=$(SECOND)

YOSYS_INCLUDE_FLAGS := $(addprefix -I,$(VERILOG_INCLUDE))

#---------------------------------------------------------------------------------------
# Default target
#---------------------------------------------------------------------------------------
.DEFAULT_GOAL := synthesize_design

#---------------------------------------------------------------------------------------
# synthesize_design — Yosys generic synthesis
#   Reads all sources in one read_verilog -sv call (preserves package ordering),
#   runs hierarchy check, generic synth, reports stats, writes JSON + netlist.
#   Log written to syn/out/asic_top_yosys_synth.log
#---------------------------------------------------------------------------------------
.PHONY: synthesize_design
synthesize_design: check-sources syn/out
	@echo "[YOSYS] Synthesizing $(TOP) ..."
	$(YOSYS) -q \
	    $(addprefix -D,$(YOSYS_DEFINES)) \
	    -p "read_verilog -sv $(YOSYS_INCLUDE_FLAGS) $(ALL_HDL)" \
	    -p "hierarchy -check -top $(TOP)" \
	    -p "synth -top $(TOP) -noabc" \
	    -p "stat" \
	    -p "write_json  syn/out/$(TOP).json" \
	    -p "write_verilog syn/out/$(TOP)_netlist.v" \
	    -l syn/out/$(TOP)_yosys_synth.log
	@echo "[YOSYS] Done. Outputs: syn/out/$(TOP).json  syn/out/$(TOP)_netlist.v"
	@echo "[YOSYS] Log:     syn/out/$(TOP)_yosys_synth.log"

#---------------------------------------------------------------------------------------
# check — quick Iverilog elaboration (no simulation; faster than full Yosys pass)
#---------------------------------------------------------------------------------------
.PHONY: check
check: check-sources
	@echo "[IVERILOG] Elaboration check ..."
	$(IVERILOG) -g2012 \
	    $(addprefix -I,$(VERILOG_INCLUDE)) \
	    $(addprefix -D,$(YOSYS_DEFINES)) \
	    -tnull \
	    $(ALL_HDL)
	@echo "[IVERILOG] OK"

#---------------------------------------------------------------------------------------
# check-sources — fail before invoking a tool if the committed manifest is stale
#---------------------------------------------------------------------------------------
.PHONY: check-sources
check-sources:
	@missing=0; \
	for source in $(ALL_HDL); do \
	    if [ ! -f "$$source" ]; then \
	        echo "[MISSING] $$source" >&2; \
	        missing=1; \
	    fi; \
	done; \
	test $$missing -eq 0
	@echo "[SOURCES] Explicit manifest OK ($(words $(ALL_HDL)) files)"

#---------------------------------------------------------------------------------------
# clean — remove all generated outputs
#---------------------------------------------------------------------------------------
.PHONY: clean
clean:
	@echo "[CLEAN] Removing syn/out/ ..."
	rm -rf syn/out

#---------------------------------------------------------------------------------------
# help — print target summary
#---------------------------------------------------------------------------------------
.PHONY: help
help:
	@echo ""
	@echo "IADTM_1000 ASIC Makefile"
	@echo "========================"
	@echo "  make synthesize_design   Yosys generic synthesis → JSON + netlist"
	@echo "  make check               Iverilog elaboration check (fast)"
	@echo "  make clean               Remove syn/out/"
	@echo ""
	@echo "Override variables:"
	@echo "  YOSYS=<path>             Yosys binary (default: \$$(which yosys))"
	@echo "  IVERILOG=<path>          Iverilog binary (default: \$$(which iverilog))"
	@echo ""

#---------------------------------------------------------------------------------------
# Directory creation
#---------------------------------------------------------------------------------------
syn/out:
	mkdir -p $@
