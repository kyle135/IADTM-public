#------------------------------------------------------------------------------
# Neo Geo console unit — standalone lint/build/sim flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := consoles
UNIT_NAME := ng
TOP_NAME  := ng
VERILATOR_USE_UVM := 0

# One C++ compile job by default: the mot_68000 build is large, and parallel jobs have
# exhausted memory on the shared hosts. Override per run when the machine is idle.
VERILATOR_BUILD_JOBS ?= 1

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/ng_filelist.mk)

.DEFAULT_GOAL := help

TOPS := $(sort $(NG_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Test ROM: sw/ng_gate1.s, assembled with mot_68000's vasm into a 128 KiB system
# ROM image and converted to 16-bit $readmemh words (sw/out/ng_gate1.hex). The
# system bench reads it from that path, relative to this directory.
#------------------------------------------------------------------------------
PYTHON  ?= python3
NG_VASM ?= $(MOT_68000_DIRECTORY)/sw/bin/vasm
NG_MKHEX := $(MOT_68000_DIRECTORY)/sw/mkhex.py
NG_SW_HEX := sw/out/ng_gate1.hex

sw/out/%.hex: sw/%.s $(NG_MKHEX)
	@mkdir -p sw/out
	$(NG_VASM) -Fbin -m68000 -no-opt -quiet -L sw/out/$*.lst -o sw/out/$*.bin $<
	$(PYTHON) $(NG_MKHEX) sw/out/$*.bin $@

# Rebuild the benches when a source changes, and assemble the ROM before the run.
.verilator.compile.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(NG_HVL_DIRECTORY)/ng_map_ref.svh
.verilator.simulate.timestamp: $(NG_SW_HEX)

.PHONY: help sim sw verilator_compile_for_simulation verilator_all clean

help:
	@echo "Targets:"
	@echo "  verilator_all / sim  - Assemble the test ROM, compile and run: $(NG_TOPS)"
	@echo "  sw                   - Assemble sw/ng_gate1.s into $(NG_SW_HEX)"
	@echo "  clean                - Remove generated build artifacts"
	@echo ""
	@echo "Builds use VERILATOR_BUILD_JOBS=$(VERILATOR_BUILD_JOBS) C++ jobs."
	@echo "ng_tb takes +SROM=<hex> and +PROM=<hex> to run other ROM images."

sim: verilator_all
sw: $(NG_SW_HEX)

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -f *_verilator_lint.log *_verilator_compile.log *_verilator_sim.log
	-rm -rf obj_dir obj_dir_*
	-rm -rf sw/out
	-rm -f *.vcd
