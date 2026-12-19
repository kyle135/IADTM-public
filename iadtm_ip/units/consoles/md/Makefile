# Author: Kyle D. Gilsdorf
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
	sw/out/md_gate5.hex sw/out/md_gate6.hex sw/out/md_gate7.hex sw/out/md_gate8.hex \
	sw/out/md_gate9.hex \
	sw/out/.md_fm_gen.stamp
MD_Z80ASM := sw/z80asm.py

# Z80 programs (sw/*_z80.asm) assemble with sw/z80asm.py (the host has no SDCC); a
# 68000 cartridge that carries one includes the binary with incbin.
sw/out/%_z80.bin: sw/%_z80.asm $(MD_Z80ASM)
	@mkdir -p sw/out
	$(PYTHON) $(MD_Z80ASM) $< $@ sw/out/$*_z80.lst

sw/out/md_gate3.hex: sw/out/md_gate3_z80.bin
sw/out/md_gate4.hex: sw/out/md_gate4_z80.bin
sw/out/md_gate7.hex: sw/out/md_gate7_z80.bin
sw/out/md_gate8.hex: sw/out/md_gate8_z80.bin
sw/out/md_gate9.hex: sw/out/md_gate9_z80.bin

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

# Gate 8: the script md_fm_tb plays and its expected samples. The operators' model is
# ng's (ng/sw/ng_fm_gen.py).
MD_FM_GEN := sw/md_fm_gen.py
sw/out/.md_fm_gen.stamp: $(MD_FM_GEN) ../ng/sw/ng_fm_gen.py
	@mkdir -p sw/out
	$(PYTHON) $(MD_FM_GEN) sw/out
	@touch $@

# The YM2612 against ymfm (BSD-3-Clause, https://github.com/aaronsgiles/ymfm; not stored
# here). For each seed, sw/md_fm_gen.py writes a script and its model's samples,
# sw/md_fm_ref.cpp plays the script on ymfm's ym2612, and md_fm_tb runs md_ym2612 against
# ymfm's samples; the model's must equal ymfm's too. YMFM is ymfm's top directory.
FM_SEEDS   ?= 1 2 3
FM_REF_DIR ?= /tmp/md_fm_ref
fm_ref_check:
	@test -n "$(YMFM)" || (echo "usage: make fm_ref_check YMFM=<ymfm source dir>"; exit 2)
	mkdir -p $(FM_REF_DIR)
	g++ -std=c++14 -O2 -w -I$(YMFM)/src sw/md_fm_ref.cpp $(YMFM)/src/ymfm_adpcm.cpp \
	    $(YMFM)/src/ymfm_ssg.cpp -o $(FM_REF_DIR)/md_fm_ref
	$(VERILATOR) --binary --sv --timing --top-module md_fm_tb -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(FM_REF_DIR)/obj -o sim \
	    $(MD_HDL_DIRECTORY)/md_fm.sv $(MD_HDL_DIRECTORY)/md_ym2612.sv $(MD_HVL_DIRECTORY)/md_fm_tb.sv
	@set -e; set -o pipefail; for seed in $(FM_SEEDS); do \
	    d=$(FM_REF_DIR)/seed_$$seed; \
	    $(PYTHON) $(MD_FM_GEN) $$d $$seed; \
	    $(FM_REF_DIR)/md_fm_ref $$d/md_fm_writes.hex $$(wc -l < $$d/md_fm_expect.hex) > $$d/ymfm.hex; \
	    cmp $$d/md_fm_expect.hex $$d/ymfm.hex; \
	    echo "seed $$seed: the model equals ymfm in all $$(wc -l < $$d/ymfm.hex) samples"; \
	    $(FM_REF_DIR)/obj/sim +WRITES=$$d/md_fm_writes.hex +EXPECT=$$d/ymfm.hex | grep -E 'check|PASS|FAIL'; \
	done

# Gate 9: the player. sw/md_play.cpp runs a cartridge image on hvl/md_play_top.sv and
# records frames and sound; `make play ROM=<bin>` runs it, and `make mame_check ROM=<bin>`
# runs MAME on the same image with the same buttons and compares (MAME is GPL-2.0+ and
# only run, not built in or copied), each time with a new, empty battery RAM directory.
# Images are the user's own and are not stored here.
PLAY_DIR     ?= /tmp/md_play
PLAY_THREADS ?= 1
PLAY_OUT     ?= $(PLAY_DIR)/$(basename $(notdir $(ROM)))
FRAMES ?= 600
PADS   ?=
PPM    ?= 0
MAME   ?= mame
MAME_DIR = $(abspath $(PLAY_OUT))/mame
MD_PLAY := $(PLAY_DIR)/obj/md_play
MD_PLAY_HDL := $(filter-out %_tb.sv %md_rom_model.sv,$(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES))

player: $(MD_PLAY)
$(MD_PLAY): sw/md_play.cpp $(MD_PLAY_HDL) $(NG_HDL_DIRECTORY)/ng_fm_tables.svh
	@mkdir -p $(PLAY_DIR)
	$(VERILATOR) --cc --exe --build -j $(VERILATOR_BUILD_JOBS) --sv --top-module md_play_top \
	    -O3 --x-assign fast --x-initial fast --noassert --threads $(PLAY_THREADS) \
	    -CFLAGS "-O3 -march=native -std=c++17" -MAKEFLAGS "OPT_FAST=-O3" \
	    -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(PLAY_DIR)/obj -o md_play \
	    $(MD_PLAY_HDL) $(abspath sw/md_play.cpp)

play: $(MD_PLAY)
	@test -f "$(ROM)" || (echo "usage: make play ROM=<bin> [FRAMES=n PADS=\"frame:length:BUTTONS ...\" PPM=n SAVE=<file> PLAY_OUT=<dir>]"; exit 2)
	mkdir -p $(PLAY_OUT)
	$(MD_PLAY) --rom $(ROM) --out $(PLAY_OUT) --frames $(FRAMES) --ppm $(PPM) --pads "$(PADS)" $(if $(SAVE),--save $(SAVE))

# MAME 0.242 can crash while it exits, with its files already written, so a run counts if the
# script left its `done` mark after the last frame.
mame_run:
	@test -f "$(ROM)" || (echo "usage: make mame_run ROM=<bin> [FRAMES=n PADS=...]"; exit 2)
	mkdir -p $(MAME_DIR)/cfg
	rm -f $(MAME_DIR)/done
	mktemp -d $(MAME_DIR)/nv.XXXXXX > $(MAME_DIR)/nvram.txt
	cd $(MAME_DIR) && MAME_OUT=. MAME_FRAMES=$$(($(FRAMES) + 5)) MAME_PADS="$(PADS)" \
	    $(MAME) genesis -cart $(abspath $(ROM)) -video none -sound none -samplerate 53267 \
	    -wavwrite sound.wav -nothrottle -noautosave -skip_gameinfo -cfg_directory cfg \
	    -nvram_directory $$(cat nvram.txt) -snapshot_directory cfg -diff_directory cfg -state_directory cfg \
	    -inipath cfg -autoboot_script $(abspath sw/md_mame_dump.lua) > mame.log 2>&1 || \
	    test -f done || (cat mame.log; exit 1)

# The 68000's speed under different loads, on md and on MAME.
timing_check: sw/out/md_timing.hex $(MD_PLAY)
	$(MAKE) play mame_run ROM=sw/out/md_timing.bin FRAMES=90 PLAY_OUT=$(PLAY_DIR)/md_timing \
	    SAVE=$(PLAY_DIR)/md_timing/save.bin
	$(PYTHON) sw/md_timing.py $(PLAY_DIR)/md_timing/save.bin \
	    $$(find $$(cat $(PLAY_DIR)/md_timing/mame/nvram.txt) -type f)

mame_check: play mame_run
	$(PYTHON) sw/md_mame_cmp.py $(PLAY_OUT) $(MAME_DIR) $(CMP_ARGS)

sw/out/%.hex: sw/%.s $(MD_MKHEX)
	@mkdir -p sw/out
	$(MD_VASM) -Fbin -m68000 -no-opt -quiet -L sw/out/$*.lst -o sw/out/$*.bin $<
	$(PYTHON) $(MD_MKHEX) sw/out/$*.bin $@

# Rebuild the benches when a source changes, and assemble the ROM before the run.
.verilator.compile.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(MD_HVL_DIRECTORY)/md_map_ref.svh $(NG_HDL_DIRECTORY)/ng_fm_tables.svh
.verilator.simulate.timestamp: $(MD_SW_HEX)

# tools.mk's Verilator recipe builds every top in one shell command, and each top's part
# names every source: with 20 tops that passes the kernel's 128 KiB limit on one argument.
# Verilator reads the sources from a file list (-f) instead, written here; `private`
# keeps the file list's own rule on the real lists. (ng's Makefile does the same.)
MD_VERILATOR_SRCS := $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)
MD_VERILATOR_F    := obj_dir_filelist/verilator.f
$(MD_VERILATOR_F): $(MAKEFILE_LIST)
	@mkdir -p $(@D)
	@printf '%s\n' $(MD_VERILATOR_SRCS) > $@
.verilator.compile.timestamp: $(MD_VERILATOR_F)
.verilator.compile.timestamp: private VERILOG_HDL_FILES := -f $(abspath $(MD_VERILATOR_F))
.verilator.compile.timestamp: private VERILOG_HVL_FILES :=

# The same for Questa (tools.mk's .questa.* flow, which units reach through questa_all).
.questa.comp_sv.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(MD_HVL_DIRECTORY)/md_map_ref.svh $(NG_HDL_DIRECTORY)/ng_fm_tables.svh
.questa.simulate.timestamp: $(MD_SW_HEX)

.PHONY: help sim sw verilator_compile_for_simulation verilator_all questa_all fm_ref_check player play mame_run mame_check timing_check clean

help:
	@echo "Targets:"
	@echo "  verilator_all / sim  - Assemble the test ROMs, compile and run: $(MD_TOPS)"
	@echo "  questa_all           - The same benches with Questa"
	@echo "  sw                   - Assemble the test ROMs into $(MD_SW_HEX)"
	@echo "  fm_ref_check YMFM=<dir> - md_ym2612 and its model against ymfm, seeds FM_SEEDS"
	@echo "  play ROM=<bin>       - Run a cartridge image: FRAMES, PADS, PPM, SAVE, PLAY_OUT"
	@echo "  mame_check ROM=<bin> - The same, then compare frames and sound with MAME's"
	@echo "  timing_check         - sw/md_timing.s on md and MAME: the 68000's speed under load"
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
