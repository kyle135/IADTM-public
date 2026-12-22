#=======================================================================================
#  Copyright (c) 2026 It's All Digital to Me
#  SPDX-License-Identifier: CERN-OHL-P-2.0
#  Author: Kyle D. Gilsdorf
#  File:    iadtm_asic/IADTM_1000/Makefile
#  Purpose: ASIC build entry point — LibreLane/slang synthesis for asic_top (sky130 target)
#
#  Targets:
#    synthesize_design  — LibreLane synthesis (slang frontend) via the shared iadtm_ip flow (default)
#    synth-generic      — Technology-independent Yosys/slang synthesis with cell statistics
#    check              — Verilator lint-only elaboration of asic_top
#    sim                — Boot asic_top from its ROM in Verilator, with models of the black boxes
#    sim-cores          — Four-core test on asic_top: contention, atomics, interrupts, run control
#    sim-axi            — External SRAM and UART1 test on asic_top, at its pins
#    boot_rom           — Assemble sw/boot_rom.S and regenerate the boot ROM's package
#    check-tools        — Fail if installed tools differ from syn/tools.lock
#    tool-manifest      — Record tool versions and source hashes to syn/out/tool_manifest.txt
#    clean              — Remove all generated outputs in syn/out/ and the LibreLane run directories
#    help               — Print target summary
#
#  Prerequisites:
#    Tool locations and defaults come from iadtm_ip/inc/tools.mk.
#    Verilator 5 for `make check` (VERILATOR_HOME, default /NAS/tools/verilator/5.052).
#    The native Yosys read_verilog frontend cannot parse the scoped package imports in the
#    CPU RTL, so synthesis uses the slang plugin only.
#
#  Reproducibility:
#    Set SOURCE_DATE_EPOCH to fix the build-date macros; otherwise the
#    current time is used and recorded in the tool manifest.
#
#  Paths:
#    IADTM_IP    — relative path to iadtm_ip (RTL sub-units)
#=======================================================================================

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
# Shared iadtm_ip tool configuration and LibreLane flow (librelane_synth, librelane, ...)
#   The runner reads these sources with the slang frontend; --keep-hierarchy is required
#   because asic_top has an inout port (data_io) that slang cannot inline.
#---------------------------------------------------------------------------------------
IADTM_IP_DIRECTORY   := $(abspath $(IADTM_IP))
IP_NAME              := asic
UNIT_NAME            := IADTM_1000
TOP_NAME             := $(TOP)
VERILOG_HDL_FILES    := $(ALL_HDL)
LIBRELANE_TOP        := $(TOP)
LIBRELANE_CLOCK_PORT := i_clk
# The black boxes are dropped from the slang-normalized netlist; LibreLane needs their
# declarations as models so lint and synthesis can resolve the instances.
LIBRELANE_EXTRA_VERILOG_MODELS := $(abspath syn/blackbox_stubs.sv)
# As in mips32_1x2: the default strategy (AREA 0) does not finish on the CPU's FPU logic.
# \u0020 is a JSON space, as Make splits this list at spaces.
LIBRELANE_CONFIG_OVERRIDES ?= 'SYNTH_STRATEGY="AREA\u00203"'

include $(IADTM_IP)/inc/tools.mk

#---------------------------------------------------------------------------------------
# Build-date macros (no ASIC source uses them since axim_uart_registers.sv was removed on
# 2026-12-08; kept for the tool manifest). Defined after the include because
# tools.mk also defines YEAR/MONTH/... and its formats differ. SOURCE_DATE_EPOCH pins them.
#---------------------------------------------------------------------------------------
SOURCE_DATE_EPOCH ?= $(shell date +%s)
export SOURCE_DATE_EPOCH
YEAR   := $(shell date -u -d @$(SOURCE_DATE_EPOCH) +%Y)
MONTH  := $(shell date -u -d @$(SOURCE_DATE_EPOCH) +%-m)
DAY    := $(shell date -u -d @$(SOURCE_DATE_EPOCH) +%-d)
HOUR   := $(shell date -u -d @$(SOURCE_DATE_EPOCH) +%-H)
MINUTE := $(shell date -u -d @$(SOURCE_DATE_EPOCH) +%-M)
SECOND := $(shell date -u -d @$(SOURCE_DATE_EPOCH) +%-S)

BUILD_DEFINES := \
    YEAR=$(YEAR) MONTH=$(MONTH) DAY=$(DAY) \
    HOUR=$(HOUR) MINUTE=$(MINUTE) SECOND=$(SECOND)

LIBRELANE_SLANG_OPTS := --keep-hierarchy $(addprefix -D,$(BUILD_DEFINES))

#---------------------------------------------------------------------------------------
# Default target
#---------------------------------------------------------------------------------------
.DEFAULT_GOAL := synthesize_design

#---------------------------------------------------------------------------------------
# synthesize_design — LibreLane synthesis through Yosys.Synthesis (sky130A / sky130_fd_sc_hd)
#   tools.mk aliases this to librelane_synth. The checks below run before any LibreLane
#   target so the sources and tool pins are verified and the manifest is recorded first.
#   Results: runs/asic_top_native/
#---------------------------------------------------------------------------------------
.PHONY: synthesize_design
synthesize_design: librelane_synth
librelane_inputs: | check-sources check-tools tool-manifest

#---------------------------------------------------------------------------------------
# synth-generic — technology-independent synthesis (slang frontend, -noabc) with statistics.
#   Comparable to the historical generic cell count; not an area estimate.
#   Log and stats: syn/out/asic_top_generic_synth.log, syn/out/asic_top_generic_stat.txt
#---------------------------------------------------------------------------------------
.PHONY: synth-generic
synth-generic: check-sources check-tools syn/out
	@echo "[YOSYS] Generic synthesis of $(TOP) (slang) ..."
	$(LIBRELANE_PREPROCESS_YOSYS) -m slang -q \
	    -l syn/out/$(TOP)_generic_synth.log \
	    -p "read_slang --top $(TOP) --keep-hierarchy $(addprefix -D,$(BUILD_DEFINES)) $(ALL_HDL)" \
	    -p "hierarchy -check -top $(TOP)" \
	    -p "synth -top $(TOP) -noabc" \
	    -p "tee -o syn/out/$(TOP)_generic_stat.txt stat -top $(TOP)"
	@echo "[YOSYS] Stats: syn/out/$(TOP)_generic_stat.txt"

#---------------------------------------------------------------------------------------
# check-tools / tool-manifest — pin and record the toolchain (syn/tools.lock)
#---------------------------------------------------------------------------------------
TOOL_ENV = VERILATOR="$(VERILATOR)" LIBRELANE_PYTHON="$(LIBRELANE_PYTHON)" \
    LIBRELANE_PREPROCESS_YOSYS="$(LIBRELANE_PREPROCESS_YOSYS)" LIBRELANE_OPENROAD="$(LIBRELANE_OPENROAD)" \
    LIBRELANE_RUNTIME_LIB_DIR="$(LIBRELANE_RUNTIME_LIB_DIR)" LIBRELANE_PDK_ROOT="$(LIBRELANE_PDK_ROOT)" \
    HDL_FILES="$(ALL_HDL)"

.PHONY: check-tools tool-manifest
check-tools:
	@$(TOOL_ENV) bash syn/tool_manifest.sh check syn/tools.lock

tool-manifest: syn/out
	@$(TOOL_ENV) bash syn/tool_manifest.sh manifest syn/tools.lock syn/out/tool_manifest.txt

#---------------------------------------------------------------------------------------
# check — Verilator lint-only elaboration of asic_top (no simulation). Errors fail the
#   target; warnings are reported but not fatal. Lint and style warnings, and the
#   mixed-`timescale warnings, are left out: this checks that the hierarchy elaborates.
#---------------------------------------------------------------------------------------
.PHONY: check
check: check-sources
	@echo "[VERILATOR] Elaboration check ..."
	$(VERILATOR) --lint-only -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	    $(addprefix -I,$(VERILOG_INCLUDE)) \
	    $(addprefix -D,$(BUILD_DEFINES)) \
	    --top-module $(TOP) \
	    $(ALL_HDL)
	@echo "[VERILATOR] OK"

#---------------------------------------------------------------------------------------
# sim, sim-cores — asic_top in Verilator. SYNTHESIS is defined so the boot ROM is the ASIC
#   build's; hvl/asic_top_models.sv models the two black boxes, so their stubs are left out.
#   sim boots the chip's own boot ROM. sim-cores puts the four-core test sw/cores_test.S in its
#   place, and runs it with a DDR2 that always answers and with one that stalls. sim-axi does the
#   same with sw/axi_test.S, the external SRAM and UART1 test.
#---------------------------------------------------------------------------------------
SIM_HDL    = $(filter-out syn/blackbox_stubs.sv,$(ALL_HDL)) hvl/asic_top_models.sv
SIM_BUILD  = $(VERILATOR) --binary --sv --timing -j $(or $(VERILATOR_BUILD_JOBS),2) -DSYNTHESIS \
    -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP \
    $(addprefix -I,$(VERILOG_INCLUDE)) $(addprefix -D,$(BUILD_DEFINES))
IMAGE_TOOL = $(IADTM_IP)/units/cpu/mips32_1x2/scripts/boot_rom_image.py
CORES_PKG  = obj_dir_cores_image/boot_rom_image_pkg.sv
AXI_PKG    = obj_dir_axi_image/boot_rom_image_pkg.sv

.PHONY: sim sim-cores sim-axi
sim: check-sources
	python3 $(IMAGE_TOOL) sw/boot_rom.hex $(BOOT_ROM_PKG) --check
	$(SIM_BUILD) --top-module asic_top_tb --Mdir obj_dir_sim -o Vasic_top_tb $(SIM_HDL) hvl/asic_top_tb.sv
	./obj_dir_sim/Vasic_top_tb

sim-cores: check-sources
	mkdir -p $(dir $(CORES_PKG))
	python3 $(IMAGE_TOOL) sw/cores_test.hex $(CORES_PKG)
	$(SIM_BUILD) --top-module asic_top_cores_tb --Mdir obj_dir_cores -o Vasic_top_cores_tb \
	    $(subst $(BOOT_ROM_PKG),$(CORES_PKG),$(SIM_HDL)) hvl/asic_top_cores_tb.sv
	./obj_dir_cores/Vasic_top_cores_tb
	./obj_dir_cores/Vasic_top_cores_tb +STALL=60

sim-axi: check-sources
	mkdir -p $(dir $(AXI_PKG))
	python3 $(IMAGE_TOOL) sw/axi_test.hex $(AXI_PKG)
	$(SIM_BUILD) --top-module asic_top_axi_tb --Mdir obj_dir_axi -o Vasic_top_axi_tb \
	    $(subst $(BOOT_ROM_PKG),$(AXI_PKG),$(SIM_HDL)) hvl/asic_top_axi_tb.sv
	./obj_dir_axi/Vasic_top_axi_tb
	./obj_dir_axi/Vasic_top_axi_tb +STALL=60

#---------------------------------------------------------------------------------------
# boot_rom, cores_test_image, axi_test_image — assemble sw/*.S after a change (binutils for little-endian MIPS).
#   The .hex files and the boot ROM's package are committed, so nothing else needs them.
#---------------------------------------------------------------------------------------
MIPS_CROSS ?= mipsel-linux-gnu-

.PHONY: boot_rom cores_test_image axi_test_image
boot_rom: sw/boot_rom.hex
	python3 $(IMAGE_TOOL) $< $(BOOT_ROM_PKG)
cores_test_image: sw/cores_test.hex
axi_test_image: sw/axi_test.hex

sw/%.hex: sw/%.S
	mkdir -p obj_dir_sw
	$(MIPS_CROSS)as -EL -march=mips32r2 -mabi=32 -mno-shared --fatal-warnings $< -o obj_dir_sw/$*.o
	$(MIPS_CROSS)ld -EL -nostdlib -Ttext=0xBFC00000 -e _start obj_dir_sw/$*.o -o obj_dir_sw/$*.elf
	$(MIPS_CROSS)objcopy -O binary -j .text obj_dir_sw/$*.elf obj_dir_sw/$*.bin
	python3 $(IADTM_IP)/units/cpu/mips32_1/sw/tools/bin_to_word_hex.py obj_dir_sw/$*.bin $@ --endian little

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
# check-warnings — same elaboration with all lint warnings enabled (-Wall). Not fatal; the
#   full report and a per-category count are kept so warnings can be triaged and tracked.
#   Report: syn/out/verilator_warnings.log
#---------------------------------------------------------------------------------------
.PHONY: check-warnings
check-warnings: check-sources syn/out
	@echo "[VERILATOR] Full warning report ..."
	-$(VERILATOR) --lint-only -Wall -Wno-fatal -Wno-TIMESCALEMOD \
	    $(addprefix -I,$(VERILOG_INCLUDE)) \
	    $(addprefix -D,$(BUILD_DEFINES)) \
	    --top-module $(TOP) \
	    $(ALL_HDL) > syn/out/verilator_warnings.log 2>&1
	@echo "[VERILATOR] Warnings by category:"
	@grep -oE '^%Warning-[A-Z0-9_]+' syn/out/verilator_warnings.log | sort | uniq -c | sort -rn || true
	@echo "[VERILATOR] Errors: $$(grep -c '^%Error' syn/out/verilator_warnings.log || true)"

#---------------------------------------------------------------------------------------
# clean — remove all generated outputs
#---------------------------------------------------------------------------------------
.PHONY: clean
clean:
	@echo "[CLEAN] Removing syn/out/, .librelane_prep/ runs/ and obj_dir_*/ ..."
	rm -rf syn/out .librelane_prep runs obj_dir_sim obj_dir_cores obj_dir_cores_image obj_dir_axi obj_dir_axi_image obj_dir_sw

#---------------------------------------------------------------------------------------
# help — print target summary
#---------------------------------------------------------------------------------------
.PHONY: help
help:
	@echo ""
	@echo "IADTM_1000 ASIC Makefile"
	@echo "========================"
	@echo "  make synthesize_design   LibreLane synthesis (slang frontend), default"
	@echo "  make synth-generic       Technology-independent synthesis with cell statistics"
	@echo "  make check               Verilator lint-only elaboration check"
	@echo "  make check-warnings      Elaboration with all lint warnings, categorized"
	@echo "  make sim                 Boot asic_top in simulation (black boxes modelled)"
	@echo "  make sim-cores           Four-core test on asic_top in simulation"
	@echo "  make sim-axi             External SRAM and UART1 test on asic_top in simulation"
	@echo "  make boot_rom            Rebuild the boot ROM from sw/boot_rom.S"
	@echo "  make check-tools         Verify tool versions against syn/tools.lock"
	@echo "  make tool-manifest       Record tool versions and source hashes"
	@echo "  make clean               Remove syn/out/, .librelane_prep/ and runs/"
	@echo ""
	@echo "Override variables:"
	@echo "  VERILATOR_HOME=<path>    Verilator install (default: /NAS/tools/verilator/5.052)"
	@echo "  SOURCE_DATE_EPOCH=<s>    Pin the build-date macros for reproducible runs"
	@echo "  LIBRELANE_*              See iadtm_ip/inc/tools.mk"
	@echo ""

#---------------------------------------------------------------------------------------
# Directory creation
#---------------------------------------------------------------------------------------
syn/out:
	mkdir -p $@
