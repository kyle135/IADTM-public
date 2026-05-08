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
#    IADTM_IP    — relative path to iadtm_ip   (RTL sub-units)
#    IADTM_FPGA  — relative path to iadtm_fpga (ddr_arb.sv source until Phase 3)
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
IADTM_IP   := ../../iadtm_ip
IADTM_FPGA := ../../iadtm_fpga

#---------------------------------------------------------------------------------------
# Source collection
#
# Include paths for `include directives inside submodules
#   axim_uart needs its inc/ directory (axim_uart_registers.vh)
#---------------------------------------------------------------------------------------
VERILOG_INCLUDE := \
    $(IADTM_IP)/units/axim/axim_uart/inc

# Package files — must be read FIRST; scoped to the same three unit directories
# used by the SoC hierarchy (cpu / ahb / axim) to avoid pulling in unrelated
# packages (floating_point, dsp, etc.) that have their own compile issues.
PKG_FILES   := $(shell find $(IADTM_IP)/units/cpu  -path "*/hdl/*_pkg.sv" ! -name "*_tb.sv") \
               $(shell find $(IADTM_IP)/units/ahb  -path "*/hdl/*_pkg.sv" ! -name "*_tb.sv") \
               $(shell find $(IADTM_IP)/units/axim -path "*/hdl/*_pkg.sv" ! -name "*_tb.sv")

# All HDL files from iadtm_ip RTL sub-units (exclude hvl/, tb files, pkgs already listed)
# alu_unsorted.sv, cause.sv, processor_id.sv, tlb.sv are raw code fragments
# (no module/package declaration) — exclude from synthesis
IP_CPU_HDL  := $(shell find $(IADTM_IP)/units/cpu  -path "*/hdl/*.sv" ! -name "*_tb.sv" \
                  ! -name "*_pkg.sv" \
                  ! -name "alu_unsorted.sv" \
                  ! -name "cause.sv" \
                  ! -name "processor_id.sv" \
                  ! -name "tlb.sv")
IP_AHB_HDL  := $(shell find $(IADTM_IP)/units/ahb  -path "*/hdl/*.sv" ! -name "*_tb.sv" \
                  ! -name "*_pkg.sv")
# Only axim_sram and axim_uart are instantiated in the SoC hierarchy under asic_top.
# The remaining axim IPs (i2c, spi, bram, axis_dma, fifo, gpio) are excluded since
# they are not instantiated and contain source-level issues (C-style 0x literals, etc.)
IP_AXIM_HDL := $(shell find $(IADTM_IP)/units/axim/axim_sram -path "*/hdl/*.sv" ! -name "*_tb.sv" \
                  ! -name "*_pkg.sv") \
               $(shell find $(IADTM_IP)/units/axim/axim_uart -path "*/hdl/*.sv" ! -name "*_tb.sv" \
                  ! -name "*_pkg.sv" ! -name "axim_uart_registers.sv")

# Fixed-point math modules — instantiated by ALU (add_subtract, compare, count, multiply, divide, shift)
IP_MATH_HDL := $(shell find $(IADTM_IP)/units/math/fixed_point -path "*/hdl/*.sv" ! -name "*_tb.sv" \
                  ! -name "*_pkg.sv")

# Basic combinational logic — behavioral bit-wise ops instantiated by alu_logical
IP_BCL_HDL  := $(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_and.sv \
               $(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_nor.sv \
               $(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_or.sv \
               $(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_xor.sv

# Cache — direct-mapped I$/D$ caches instantiated by mips32_1x2.
# Blackboxed in syn/blackbox_stubs.sv because direct_mapped_cache_controller uses
# packed structs (cache_entry_t) unsupported by Yosys 0.63.

# ddr_arb — lives in FPGA tree until Phase 3 migration
DDR_ARB_SV  := $(IADTM_FPGA)/Xilinx/XCK70T/hdl/ddr_arb.sv

# Black-box stubs + ASIC top
BB_STUBS    := syn/blackbox_stubs.sv
ASIC_TOP    := hdl/asic_top.sv

# Final ordered source list: pkg → RTL units → ddr_arb → stubs → top
ALL_HDL := \
    $(PKG_FILES) \
    $(IP_CPU_HDL) \
    $(IP_AHB_HDL) \
    $(IP_AXIM_HDL) \
    $(IP_MATH_HDL) \
    $(IP_BCL_HDL) \
    $(DDR_ARB_SV) \
    $(BB_STUBS) \
    $(ASIC_TOP)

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
synthesize_design: syn/out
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
check:
	@echo "[IVERILOG] Elaboration check ..."
	$(IVERILOG) -g2012 \
	    $(addprefix -I,$(VERILOG_INCLUDE)) \
	    $(addprefix -D,$(YOSYS_DEFINES)) \
	    -tnull \
	    $(ALL_HDL)
	@echo "[IVERILOG] OK"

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
