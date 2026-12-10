#------------------------------------------------------------------------------
# Mega Drive / Genesis console unit — standalone lint/build/sim flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := consoles
UNIT_NAME := md
TOP_NAME  := md
VERILATOR_USE_UVM := 0

# One C++ compile job by default: the mot_68000 build is large, and parallel jobs have
# exhausted memory on the shared hosts. Override per run when the machine is idle.
VERILATOR_BUILD_JOBS ?= 1

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/md_filelist.mk)

.DEFAULT_GOAL := help

TOPS := $(sort $(MD_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Test ROMs: sw/md_gate<n>.s, one per system bench, assembled with mot_68000's
# vasm into cartridge images of 16-bit $readmemh words (sw/out/<name>.hex). The
# system benches read them from those paths, relative to this directory.
#------------------------------------------------------------------------------
PYTHON  ?= python3
MD_VASM ?= $(MOT_68000_DIRECTORY)/sw/bin/vasm
MD_MKHEX := $(MOT_68000_DIRECTORY)/sw/mkhex.py
MD_SW_HEX := sw/out/md_gate1.hex sw/out/md_gate2.hex sw/out/md_gate3.hex sw/out/md_gate4.hex \
	sw/out/md_gate5.hex sw/out/md_gate6.hex sw/out/md_gate7.hex
MD_Z80ASM := sw/z80asm.py

# Z80 programs (sw/*_z80.asm) assemble with sw/z80asm.py (the host has no SDCC); a
# 68000 cartridge that carries one includes the binary with incbin.
sw/out/%_z80.bin: sw/%_z80.asm $(MD_Z80ASM)
	@mkdir -p sw/out
	$(PYTHON) $(MD_Z80ASM) $< $@ sw/out/$*_z80.lst

sw/out/md_gate3.hex: sw/out/md_gate3_z80.bin
sw/out/md_gate4.hex: sw/out/md_gate4_z80.bin
sw/out/md_gate7.hex: sw/out/md_gate7_z80.bin

# Gate 5: sw/md_gate5_gen.py writes the screens' data (included by sw/md_gate5.s) and
# the reference frames hvl/md_gate5_tb.sv compares with (the stamp stands for them).
MD_GATE5_GEN := sw/md_gate5_gen.py
sw/out/.md_gate5_gen.stamp: $(MD_GATE5_GEN)
	@mkdir -p sw/out
	$(PYTHON) $(MD_GATE5_GEN) sw/out
	@touch $@
sw/out/md_gate5.hex: sw/out/.md_gate5_gen.stamp

# Gate 6: sw/md_gate6_gen.py, the same way (it imports md_gate5_gen's plane reference).
MD_GATE6_GEN := sw/md_gate6_gen.py
sw/out/.md_gate6_gen.stamp: $(MD_GATE6_GEN) $(MD_GATE5_GEN)
	@mkdir -p sw/out
	$(PYTHON) $(MD_GATE6_GEN) sw/out
	@touch $@
sw/out/md_gate6.hex: sw/out/.md_gate6_gen.stamp
# Gate 7 uploads Gate 6's screens by DMA and compares with the same frames.
sw/out/md_gate7.hex: sw/out/.md_gate6_gen.stamp

sw/out/%.hex: sw/%.s $(MD_MKHEX)
	@mkdir -p sw/out
	$(MD_VASM) -Fbin -m68000 -no-opt -quiet -L sw/out/$*.lst -o sw/out/$*.bin $<
	$(PYTHON) $(MD_MKHEX) sw/out/$*.bin $@

# Rebuild the benches when a source changes, and assemble the ROM before the run.
.verilator.compile.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(MD_HVL_DIRECTORY)/md_map_ref.svh
.verilator.simulate.timestamp: $(MD_SW_HEX)

# The same for Questa (tools.mk's .questa.* flow, which units reach through questa_all).
.questa.comp_sv.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(MD_HVL_DIRECTORY)/md_map_ref.svh
.questa.simulate.timestamp: $(MD_SW_HEX)

.PHONY: help sim sw verilator_compile_for_simulation verilator_all questa_all clean

help:
	@echo "Targets:"
	@echo "  verilator_all / sim  - Assemble the test ROMs, compile and run: $(MD_TOPS)"
	@echo "  questa_all           - The same benches with Questa"
	@echo "  sw                   - Assemble the test ROMs into $(MD_SW_HEX)"
	@echo "  clean                - Remove generated build artifacts"
	@echo ""
	@echo "Builds use VERILATOR_BUILD_JOBS=$(VERILATOR_BUILD_JOBS) C++ jobs."
	@echo "The system bench takes +ROM=<hex> to run another cartridge image."

sim: verilator_all
sw: $(MD_SW_HEX)

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
questa_all: .questa.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -f *_verilator_lint.log *_verilator_compile.log *_verilator_sim.log
	-rm -rf obj_dir obj_dir_*
	-rm -rf sw/out
	-rm -f *.vcd
	-rm -rf consoles_md_work
	-rm -f modelsim.ini transcript consoles_*_vsim.log
