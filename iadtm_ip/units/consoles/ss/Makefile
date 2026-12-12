#------------------------------------------------------------------------------
# Sega Saturn console unit — standalone lint/build/sim flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := consoles
UNIT_NAME := ss
TOP_NAME  := ss
VERILATOR_USE_UVM := 0

# One C++ compile job by default: the top bench carries mot_68000, and parallel jobs
# have exhausted memory on the shared hosts (as for md). Override when the host is idle.
VERILATOR_BUILD_JOBS ?= 1

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/ss_filelist.mk)

.DEFAULT_GOAL := help

TOPS := $(sort $(SS_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Gate 0 lint: the whole design with -Wall. Warnings are counted, errors fail.
#------------------------------------------------------------------------------
top_lint:
	$(VERILATOR) --lint-only --sv -Wall -Wno-fatal --top-module ss \
	    $(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES) > ss_top_lint.log 2>&1 || true
	@if grep -q '%Error' ss_top_lint.log; then grep '%Error' ss_top_lint.log; exit 1; fi
	@echo "top_lint: no errors, $$(grep -c '%Warning' ss_top_lint.log) warnings (ss_top_lint.log)"

.PHONY: help sim top_lint verilator_compile_for_simulation verilator_all questa_all clean

help:
	@echo "Targets:"
	@echo "  sim                  - top_lint, then verilator_all"
	@echo "  top_lint             - Verilator -Wall lint of the whole ss design"
	@echo "  verilator_all        - Compile and run the benches: $(SS_TOPS)"
	@echo "  questa_all           - The same benches with Questa"
	@echo "  clean                - Remove generated build artifacts"
	@echo ""
	@echo "Builds use VERILATOR_BUILD_JOBS=$(VERILATOR_BUILD_JOBS) C++ jobs."

sim: top_lint verilator_all

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
questa_all: .questa.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -f *_verilator_lint.log *_verilator_compile.log *_verilator_sim.log ss_top_lint.log
	-rm -rf obj_dir obj_dir_*
	-rm -f *.vcd
	-rm -rf consoles_ss_work
	-rm -f modelsim.ini transcript consoles_*_vsim.log
