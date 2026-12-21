# Author: Kyle D. Gilsdorf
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
# Test ROMs. 68000: sw/ng_gate<n>.s, one per system bench, assembled with
# mot_68000's vasm into 128 KiB system ROM images of 16-bit $readmemh words
# (sw/out/<name>.hex). Z80: sw/<name>_z80.s, assembled with SDCC's sdasz80 and
# linked with sdldz80, then converted to $readmemh bytes of the M ROM
# (sw/out/<name>_z80.hex): ng_gate3_z80 for ng_gate3_tb, ng_idle_z80 for the
# others. The system benches read them from those paths, relative to this
# directory.
#------------------------------------------------------------------------------
PYTHON  ?= python3
NG_VASM ?= $(MOT_68000_DIRECTORY)/sw/bin/vasm
NG_MKHEX := $(MOT_68000_DIRECTORY)/sw/mkhex.py
NG_SDASZ80 ?= sdasz80
NG_SDLDZ80 ?= sdldz80
NG_IHX2HEX := sw/ihx2hex.py
NG_SW_HEX := sw/out/ng_gate1.hex sw/out/ng_gate2.hex sw/out/ng_gate3.hex sw/out/ng_gate4.hex \
	sw/out/ng_gate5.hex sw/out/ng_gate6.hex sw/out/ng_gate7.hex \
	sw/out/ng_idle_z80.hex sw/out/ng_gate3_z80.hex

# Gate 5 data: the S ROM image, the 68000 program's tables and the expected frames,
# all from sw/ng_gate5_gen.py (the stamp stands for the four files it writes).
NG_GATE5_GEN := sw/ng_gate5_gen.py
sw/out/.ng_gate5_gen.stamp: $(NG_GATE5_GEN)
	@mkdir -p sw/out
	$(PYTHON) $(NG_GATE5_GEN) sw/out
	@touch $@
sw/out/ng_gate5.hex: sw/out/.ng_gate5_gen.stamp
NG_SW_HEX += sw/out/.ng_gate5_gen.stamp

# SSG reference: the register-write script and the expected samples for ng_ssg_tb.
sw/out/.ng_ssg_gen.stamp: sw/ng_ssg_gen.py
	@mkdir -p sw/out
	$(PYTHON) sw/ng_ssg_gen.py sw/out
	@touch $@
NG_SW_HEX += sw/out/.ng_ssg_gen.stamp

# ADPCM-A reference: the V ROM, the write script and the expected samples.
sw/out/.ng_adpcma_gen.stamp: sw/ng_adpcma_gen.py
	@mkdir -p sw/out
	$(PYTHON) sw/ng_adpcma_gen.py sw/out
	@touch $@
NG_SW_HEX += sw/out/.ng_adpcma_gen.stamp

# ADPCM-B reference: the ROM, the write script and the expected samples.
sw/out/.ng_adpcmb_gen.stamp: sw/ng_adpcmb_gen.py
	@mkdir -p sw/out
	$(PYTHON) sw/ng_adpcmb_gen.py sw/out
	@touch $@
NG_SW_HEX += sw/out/.ng_adpcmb_gen.stamp

# FM reference: the event script and the expected samples.
sw/out/.ng_fm_gen.stamp: sw/ng_fm_gen.py
	@mkdir -p sw/out
	$(PYTHON) sw/ng_fm_gen.py sw/out
	@touch $@
NG_SW_HEX += sw/out/.ng_fm_gen.stamp

# Sound mix reference: the source events and the expected stereo samples.
sw/out/.ng_snd_mix_gen.stamp: sw/ng_snd_mix_gen.py
	@mkdir -p sw/out
	$(PYTHON) sw/ng_snd_mix_gen.py sw/out
	@touch $@
NG_SW_HEX += sw/out/.ng_snd_mix_gen.stamp

# FM against ymfm (BSD-3-Clause, https://github.com/aaronsgiles/ymfm; not stored here).
# For each seed, sw/ng_fm_gen.py writes a script and its model's samples, sw/ng_fm_ref.cpp
# plays the script on ymfm's OPNA engine, and ng_fm_tb runs ng_fm against ymfm's samples;
# the model's must equal ymfm's too. YMFM is ymfm's top directory.
FM_SEEDS   ?= 1 2 3
FM_REF_DIR ?= /tmp/ng_fm_ref
fm_ref_check:
	@test -n "$(YMFM)" || (echo "usage: make fm_ref_check YMFM=<ymfm source dir>"; exit 2)
	mkdir -p $(FM_REF_DIR)
	g++ -std=c++14 -O2 -w -I$(YMFM)/src sw/ng_fm_ref.cpp $(YMFM)/src/ymfm_adpcm.cpp \
	    $(YMFM)/src/ymfm_ssg.cpp -o $(FM_REF_DIR)/ng_fm_ref
	$(VERILATOR) --binary --sv --timing --top-module ng_fm_tb -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(FM_REF_DIR)/obj -o sim \
	    $(NG_HDL_DIRECTORY)/ng_fm.sv $(NG_HVL_DIRECTORY)/ng_fm_tb.sv
	@set -e; set -o pipefail; for seed in $(FM_SEEDS); do \
	    d=$(FM_REF_DIR)/seed_$$seed; \
	    $(PYTHON) sw/ng_fm_gen.py $$d $$seed; \
	    $(FM_REF_DIR)/ng_fm_ref $$d/ng_fm_writes.hex $$(wc -l < $$d/ng_fm_expect.hex) > $$d/ymfm.hex; \
	    cmp $$d/ng_fm_expect.hex $$d/ymfm.hex; \
	    echo "seed $$seed: the model equals ymfm in all $$(wc -l < $$d/ymfm.hex) samples"; \
	    $(FM_REF_DIR)/obj/sim +WRITES=$$d/ng_fm_writes.hex +EXPECT=$$d/ymfm.hex | grep -E 'check|PASS|FAIL'; \
	done

# The outside-image checks below (bios_boot_check, cart_check and so examples_check and
# mame_check) run on NG_SIM: questa when QUESTA_HOME holds a Questa install, else
# verilator. Each Verilator bench is built alone into obj_dir_<bench>_ext/sim from the same
# sources as verilator_all, and rebuilt when one of them changes.
NG_SIM ?= $(if $(wildcard $(QUESTA_HOME_BIN)/vsim*),questa,verilator)
ifeq ($(filter questa verilator,$(NG_SIM)),)
$(error NG_SIM=$(NG_SIM): use questa or verilator)
endif
NG_EXT_SV := $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) $(NG_HVL_DIRECTORY)/ng_map_ref.svh \
	$(NG_HVL_DIRECTORY)/ng_spr_ref.svh $(NG_HDL_DIRECTORY)/ng_fm_tables.svh
# (obj_dir_filelist/verilator.f is NG_VERILATOR_F, defined below.)
obj_dir_%_ext/sim: $(NG_HVL_DIRECTORY)/%_tb.sv $(NG_EXT_SV) obj_dir_filelist/verilator.f
	$(VERILATOR) --binary --sv $(VERILATOR_TIMING) -O3 -j $(VERILATOR_BUILD_JOBS) \
	    -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --top-module $*_tb --Mdir $(@D) -o sim -f $(abspath $(NG_VERILATOR_F)) $< \
	    > $*_ext_verilator_compile.log 2>&1 || { tail -n 30 $*_ext_verilator_compile.log; exit 1; }
# NG_RUN names a run in its log's name (NG_RUN=_a, with its own BOOT_DIR), so that several can
# go at once.
# The run line for bench $(1) with plusargs $(2), its log $(IP_NAME)_$(1)$(NG_RUN)_$(NG_SIM).log,
# then the log's verdict: no simulator error or FAIL, and the bench's PASS line.
NG_EXT_DEP = $(if $(filter questa,$(NG_SIM)),.questa.comp_sv.timestamp,obj_dir_$(1)_ext/sim)
NG_RUN ?=
define NG_EXT_RUN
	set -o pipefail; $(if $(filter questa,$(NG_SIM)),$(QUESTA_VSIM_ENV) $(VSIM) -work $(IP_NAME)_$(UNIT_NAME)_work -L mtiUvm \
	    $(if $(QUESTA_DPI_CC),-dpicpppath $(QUESTA_DPI_CC)) -c -title "$(IP_NAME)_$(1)" \
	    -do "run -all;" -voptargs=+acc -t ps $(1)_tb,obj_dir_$(1)_ext/sim) $(2) | tee $(IP_NAME)_$(1)$(NG_RUN)_$(NG_SIM).log
	! grep -aqE '\*\* (Fatal|Error)|%(Error|Fatal)|FAIL' $(IP_NAME)_$(1)$(NG_RUN)_$(NG_SIM).log
	grep -aq '\[$(1)_tb\] PASS' $(IP_NAME)_$(1)$(NG_RUN)_$(NG_SIM).log
endef

# Gate 7 BIOS boot with ngdevkit's nullbios (LGPL-3.0, https://github.com/dciabrin/ngdevkit;
# not stored here). NGDEVKIT is an ngdevkit tree in which nullbios/rom/aes-bios.bin has been
# built with the m68k-neogeo-elf toolchain. Its words are byte-swapped, as BIOS dumps are;
# dd swaps them back and mkhex turns them into $readmemh words under BOOT_DIR (in the
# ignored sw/out/). ng_boot_tb then boots it on NG_SIM, with sw/ng_boot_cart.s as the
# cartridge. Not part of questa_all or verilator_all, as it needs the outside image, nor in
# the shared filelist: it is compiled here instead (for Questa, into the same library).
BOOT_DIR ?= sw/out/nullbios
bios_boot_check: $(call NG_EXT_DEP,ng_boot) sw/out/ng_boot_cart.hex sw/out/ng_idle_z80.hex
	@test -n "$(NGDEVKIT)" || (echo "usage: make bios_boot_check NGDEVKIT=<ngdevkit tree with nullbios built>"; exit 2)
	@test -f "$(NGDEVKIT)/nullbios/rom/aes-bios.bin" || (echo "$(NGDEVKIT)/nullbios/rom/aes-bios.bin is missing: build it with make -C nullbios rom/aes-bios.bin"; exit 2)
	$(if $(filter questa,$(NG_SIM)),$(VLOG) -sv -suppress 12110 -work $(IP_NAME)_$(UNIT_NAME)_work \
	    $(call to_win,$(NG_HVL_DIRECTORY)/ng_boot_tb.sv))
	mkdir -p $(BOOT_DIR)
	dd if=$(NGDEVKIT)/nullbios/rom/aes-bios.bin of=$(BOOT_DIR)/aes-bios.bin conv=swab status=none
	$(PYTHON) $(NG_MKHEX) $(BOOT_DIR)/aes-bios.bin $(BOOT_DIR)/aes-bios.hex
	$(call NG_EXT_RUN,ng_boot,+SROM=$(BOOT_DIR)/aes-bios.hex +PROM=sw/out/ng_boot_cart.hex)

# Gate 7 with a real cartridge: nullbios (as above) boots CART, the path prefix of a
# cartridge's ROM files as ngdevkit builds them (<prefix>-p1.p1, -s1.s1, -m1.m1, -c1.c1,
# -c2.c2, -v1.v1, and -p2.p2 if there is one), in ng_cart_tb (on NG_SIM), which checks every
# pixel and writes the frames as sw/out/cart/<name>/frame_<n>.ppm and the sound as
# frame_snd.txt. The P ROMs are byte-swapped, as P ROM dumps are;
# the other images become $readmemh bytes. CART_ARGS adds plusargs (see ng_cart_tb).
# examples_check builds nothing: it runs the ngdevkit examples already built under NGEX
# (an ngdevkit-examples tree; see the README's Software Setup). Neither is part of
# questa_all or verilator_all, as both need outside images.
CART_NAME = $(notdir $(CART))
CART_DIR  = sw/out/cart/$(CART_NAME)
cart_check: $(call NG_EXT_DEP,ng_cart)
	@test -n "$(NGDEVKIT)" -a -n "$(CART)" || (echo "usage: make cart_check NGDEVKIT=<ngdevkit tree with nullbios built> CART=<ROM path prefix>"; exit 2)
	@test -f "$(NGDEVKIT)/nullbios/rom/aes-bios.bin" || (echo "$(NGDEVKIT)/nullbios/rom/aes-bios.bin is missing: build it with make -C nullbios rom/aes-bios.bin"; exit 2)
	@test -f "$(CART)-p1.p1" || (echo "$(CART)-p1.p1 is missing"; exit 2)
	$(if $(filter questa,$(NG_SIM)),$(VLOG) -sv -suppress 12110 -work $(IP_NAME)_$(UNIT_NAME)_work \
	    +incdir+$(call to_win,$(NG_HVL_DIRECTORY)) $(call to_win,$(NG_HVL_DIRECTORY)/ng_cart_tb.sv))
	mkdir -p $(BOOT_DIR) $(CART_DIR)
	dd if=$(NGDEVKIT)/nullbios/rom/aes-bios.bin of=$(BOOT_DIR)/aes-bios.bin conv=swab status=none
	$(PYTHON) $(NG_MKHEX) $(BOOT_DIR)/aes-bios.bin $(BOOT_DIR)/aes-bios.hex
	dd if=$(CART)-p1.p1 of=$(CART_DIR)/p1.bin conv=swab status=none
	$(PYTHON) $(NG_MKHEX) $(CART_DIR)/p1.bin $(CART_DIR)/p1.hex
	$(if $(wildcard $(CART)-p2.p2),dd if=$(CART)-p2.p2 of=$(CART_DIR)/p2.bin conv=swab status=none)
	$(if $(wildcard $(CART)-p2.p2),$(PYTHON) $(NG_MKHEX) $(CART_DIR)/p2.bin $(CART_DIR)/p2.hex)
	for r in s1 m1 c1 c2 v1; do xxd -p -c1 $(CART)-$$r.$$r > $(CART_DIR)/$$r.hex; done
	rm -f $(CART_DIR)/frame_*.ppm
	$(call NG_EXT_RUN,ng_cart,+SROM=$(BOOT_DIR)/aes-bios.hex +PROM=$(CART_DIR)/p1.hex +FIX=$(CART_DIR)/s1.hex \
	    $(if $(wildcard $(CART)-p2.p2),+PROM2=$(CART_DIR)/p2.hex) \
	    +MROM=$(CART_DIR)/m1.hex +C1=$(CART_DIR)/c1.hex +C2=$(CART_DIR)/c2.hex \
	    +VROM=$(CART_DIR)/v1.hex +PPM=$(CART_DIR)/frame $(CART_ARGS))

# Gate 9: the same cartridge in ng_cart_tb (zero wait states, the P ROM in one clock, as
# MAME has no wait states) and in MAME 0.242's aes driver with nullbios (NGDEVKIT's
# nullbios/rom/aes.zip) and the hash file ngdevkit writes beside the ROMs, both for
# FRAMES frames with P1's buttons JOY (hex; 1 = pressed) held from the end of frame
# JOY_FRAME, and REG_STATUS_A $00, as MAME's aes driver reads it. sw/ng_mame_dump.lua
# writes MAME's frames to sw/out/cart/<name>/mame/ and MAME records its sound there as
# snd.wav; sw/ng_mame_cmp.py requires ng's frames, given MAME's colours, to equal MAME's
# (see it for the frames that may differ). The script also logs the YM2610 writes of
# MAME's Z80: sw/ng_ym_cmp.py requires ng's Z80 to make the same ones in the same order,
# and ng_snd_replay_tb plays MAME's into ng's chip and mix, whose sound sw/ng_snd_cmp.py
# requires to follow MAME's (so the point of a frame each starts at does not count).
# Here MAME is the pixel check, so ng_cart_tb's minimum pixel and line counts are off (a
# program that writes VRAM during every picture leaves it few lines). MAME is a MAME 0.242
# binary (see the README's Software Setup).
MAME      ?= mame
FRAMES    ?= 12
JOY       ?= 00
JOY_FRAME ?= 2
MAME_DIR   = $(CART_DIR)/mame
mame_check: $(call NG_EXT_DEP,ng_snd_replay)
	@test -n "$(NGDEVKIT)" -a -n "$(CART)" || (echo "usage: make mame_check NGDEVKIT=<dir> CART=<ROM path prefix> [MAME=<mame>] [FRAMES=n JOY=hex JOY_FRAME=n]"; exit 2)
	@test -f "$(dir $(CART))neogeo.xml" || (echo "$(dir $(CART))neogeo.xml (ngdevkit's MAME hash file) is missing"; exit 2)
	rm -f $(CART_DIR)/frame_ym.txt
	$(MAKE) cart_check CART=$(CART) \
	    CART_ARGS="+FRAMES=$(FRAMES) +JOY=$(JOY) +JOY_FRAME=$(JOY_FRAME) +ROMWAIT=0 +PWAIT=0 +PROM_LAT=1 \
	    +STATUS_A=00 +MIN_FIX=0 +MIN_LINES=0 $(CART_ARGS)"
	mkdir -p $(MAME_DIR)/cfg $(MAME_DIR)/rom
	rm -f $(MAME_DIR)/f*.raw $(MAME_DIR)/writes.txt $(MAME_DIR)/ym.txt $(MAME_DIR)/replay_snd.txt
	cp $(NGDEVKIT)/nullbios/rom/aes.zip $(MAME_DIR)/rom/
	cd $(MAME_DIR) && MAME_OUT=. MAME_FRAMES=$$(($(FRAMES) + 2)) MAME_JOY=$(JOY) MAME_JOY_FRAME=$(JOY_FRAME) \
	    $(MAME) aes -cart $(CART_NAME) -rp "$(abspath $(dir $(CART)));rom" -hash $(abspath $(dir $(CART))) \
	    -video none -sound none -samplerate 55556 -wavwrite snd.wav \
	    -nothrottle -noautosave -skip_gameinfo -cfg_directory cfg \
	    -nvram_directory cfg -snapshot_directory cfg -diff_directory cfg -state_directory cfg \
	    -inipath cfg -autoboot_script $(abspath sw/ng_mame_dump.lua) > mame.log 2>&1 || \
	    test -f f$$(printf %05d $$(($(FRAMES) + 1)))_320x224_286720.raw
	$(PYTHON) sw/ng_mame_cmp.py $(CART_DIR) $(MAME_DIR)
	$(PYTHON) sw/ng_ym_cmp.py $(CART_DIR) $(MAME_DIR)
	$(if $(filter questa,$(NG_SIM)),$(VLOG) -sv -suppress 12110 -work $(IP_NAME)_$(UNIT_NAME)_work \
	    $(call to_win,$(NG_HVL_DIRECTORY)/ng_snd_replay_tb.sv))
	$(call NG_EXT_RUN,ng_snd_replay,+YM=$(MAME_DIR)/ym.txt +VROM=$(CART_DIR)/v1.hex \
	    +OUT=$(MAME_DIR)/replay_snd.txt +FRAMES=$(FRAMES))
	$(PYTHON) sw/ng_snd_cmp.py $(MAME_DIR)/replay_snd.txt $(MAME_DIR)/snd.wav

# Gate 9 with a commercial game: GAME is a directory of the files the ZedBoard's
# ng_cart_image.py makes from the user's own ROMs and AES system ROM (c.bin ... desc.bin; no
# ROM is stored here). ng_game_tb runs it for FRAMES frames with INPUT's buttons and writes a
# picture every SHOTS frames to sw/out/game/<name>/. With MAME_GAME, the game's name in
# MAME's neogeo.xml, and MAME_ROMS, a ROM path holding that set and aes, MAME 0.242 plays the
# same input and sw/ng_game_cmp.py compares the pictures. One to two seconds a frame.
# The two machines drift a frame apart when a game waits while loading, so a button pressed
# at a fixed frame can reach the program one step sooner in one of them, and a game that
# depends on it then plays on differently. MAME_INPUT gives MAME its own script to line the
# presses up again: sw/ng_game_input_p1.txt has those from frame 1300 on one frame later.
GAME_NAME  = $(notdir $(patsubst %/,%,$(GAME)))
GAME_OUT   = $(abspath sw/out/game/$(GAME_NAME))
INPUT     ?= sw/ng_game_input.txt
MAME_INPUT ?= $(INPUT)
SHOTS     ?= 60
MAME_HASH ?= /usr/share/games/mame/hash
game_check: $(call NG_EXT_DEP,ng_game)
	@test -f "$(GAME)/desc.bin" || (echo "usage: make game_check GAME=<image files> FRAMES=n [SHOTS=n INPUT=file] [MAME_GAME=<set> MAME_ROMS=<path> MAME=<mame> MAME_INPUT=file]"; exit 2)
	$(if $(filter questa,$(NG_SIM)),$(VLOG) -sv -suppress 12110 -work $(IP_NAME)_$(UNIT_NAME)_work \
	    $(call to_win,$(NG_HVL_DIRECTORY)/ng_game_tb.sv))
	mkdir -p $(GAME_OUT)/mame/cfg
	rm -f $(GAME_OUT)/f_*.ppm $(GAME_OUT)/mame/f*.raw
	$(call NG_EXT_RUN,ng_game,+DIR=$(abspath $(GAME)) +FRAMES=$(FRAMES) +SHOTS=$(SHOTS) +INPUT=$(INPUT) +OUT=$(GAME_OUT)/f)
ifneq ($(MAME_GAME),)
	cd $(GAME_OUT)/mame && MAME_OUT=. MAME_FRAMES=$$(($(FRAMES) + 6)) MAME_SHOTS=$(SHOTS) MAME_INPUT=$(abspath $(MAME_INPUT)) \
	    $(MAME) aes -bios asia -cart1 $(MAME_GAME) -rp "$(MAME_ROMS)" -hash $(MAME_HASH) \
	    -video none -sound none -nothrottle -noautosave -skip_gameinfo -cfg_directory cfg -nvram_directory cfg \
	    -inipath cfg -autoboot_delay 0 -autoboot_script $(abspath sw/ng_mame_game.lua) > mame.log 2>&1 || \
	    test -s ym.txt
	$(PYTHON) sw/ng_game_cmp.py $(GAME_OUT)/f $(GAME_OUT)/mame
endif

examples_check:
	@test -n "$(NGEX)" || (echo "usage: make examples_check NGDEVKIT=<dir> NGEX=<ngdevkit-examples tree, examples built>"; exit 2)
	$(MAKE) cart_check CART=$(NGEX)/01-helloworld/build/rom/01_helloworld CART_ARGS="+MIN_FIX=500"
	$(MAKE) cart_check CART=$(NGEX)/02-sprite/build/rom/02_sprite \
	    CART_ARGS="+MIN_FIX=500 +MIN_SPR=1000 +JOY=08 +EXPECT_DX=1 +FRAMES=10"

# The Z80 rule is the more specific pattern, so make prefers it for *_z80 sources.
sw/out/%_z80.hex: sw/%_z80.s $(NG_IHX2HEX)
	@mkdir -p sw/out
	$(NG_SDASZ80) -l -o sw/out/$*_z80.rel $<
	$(NG_SDLDZ80) -i sw/out/$*_z80.ihx sw/out/$*_z80.rel > /dev/null
	$(PYTHON) $(NG_IHX2HEX) sw/out/$*_z80.ihx $@

sw/out/%.hex: sw/%.s $(NG_MKHEX)
	@mkdir -p sw/out
	$(NG_VASM) -Fbin -m68000 -no-opt -quiet -L sw/out/$*.lst -o sw/out/$*.bin $<
	$(PYTHON) $(NG_MKHEX) sw/out/$*.bin $@

# Rebuild the benches when a source changes, and assemble the ROM before the run.
.verilator.compile.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(NG_HVL_DIRECTORY)/ng_map_ref.svh $(NG_HVL_DIRECTORY)/ng_spr_ref.svh $(NG_HDL_DIRECTORY)/ng_fm_tables.svh
.verilator.simulate.timestamp: $(NG_SW_HEX)

# tools.mk's Verilator recipe builds every top in one shell command, and each top's part
# names every source: with 22 tops that passes the kernel's 128 KiB limit on one argument.
# Verilator reads the sources from a file list (-f) instead, written here; `private`
# keeps the file list's own rule on the real lists.
NG_VERILATOR_SRCS := $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)
NG_VERILATOR_F    := obj_dir_filelist/verilator.f
$(NG_VERILATOR_F): $(MAKEFILE_LIST)
	@mkdir -p $(@D)
	@printf '%s\n' $(NG_VERILATOR_SRCS) > $@
.verilator.compile.timestamp: $(NG_VERILATOR_F)
.verilator.compile.timestamp: private VERILOG_HDL_FILES := -f $(abspath $(NG_VERILATOR_F))
.verilator.compile.timestamp: private VERILOG_HVL_FILES :=

# The same for Questa (tools.mk's .questa.* flow, which units reach through questa_all).
.questa.comp_sv.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(NG_HVL_DIRECTORY)/ng_map_ref.svh $(NG_HVL_DIRECTORY)/ng_spr_ref.svh $(NG_HDL_DIRECTORY)/ng_fm_tables.svh
.questa.simulate.timestamp: $(NG_SW_HEX)

.PHONY: help sim sw verilator_compile_for_simulation verilator_all questa_all fm_ref_check bios_boot_check cart_check examples_check mame_check game_check clean

help:
	@echo "Targets:"
	@echo "  questa_all           - The same benches with Questa (faster; less memory)"
	@echo "  verilator_all / sim  - Assemble the test ROMs, compile and run: $(NG_TOPS)"
	@echo "  sw                   - Assemble the test ROMs into $(NG_SW_HEX)"
	@echo "  fm_ref_check YMFM=<dir> - ng_fm and the FM model against ymfm, seeds FM_SEEDS"
	@echo "  bios_boot_check NGDEVKIT=<dir> - ngdevkit's nullbios boots sw/ng_boot_cart.s"
	@echo "  cart_check NGDEVKIT=<dir> CART=<prefix> - nullbios boots a cartridge's ROMs; every pixel checked"
	@echo "  examples_check NGDEVKIT=<dir> NGEX=<dir> - cart_check on ngdevkit examples 01 and 02"
	@echo "  mame_check NGDEVKIT=<dir> CART=<prefix> MAME=<mame> - cart_check's frames, YM2610 writes and sound against MAME 0.242"
	@echo "  game_check GAME=<dir> FRAMES=n [MAME_GAME=<set> MAME_ROMS=<path> MAME=<mame>] - a commercial game's pictures against MAME 0.242"
	@echo "  The five checks above run on NG_SIM=$(NG_SIM) (questa if QUESTA_HOME holds Questa, else verilator)."
	@echo "  clean                - Remove generated build artifacts"
	@echo ""
	@echo "Builds use VERILATOR_BUILD_JOBS=$(VERILATOR_BUILD_JOBS) C++ jobs."
	@echo "The system benches take +SROM=<hex>, +PROM=<hex> and +MROM=<hex> to run other images."

sim: verilator_all
sw: $(NG_SW_HEX)

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
questa_all: .questa.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -f *_verilator_lint.log *_verilator_compile.log *_verilator_sim.log
	-rm -rf obj_dir obj_dir_*
	-rm -rf sw/out
	-rm -f *.vcd
	-rm -rf consoles_ng_work
	-rm -f modelsim.ini transcript consoles_*_vsim.log consoles_*_questa.log consoles_*_verilator.log *_ext_verilator_compile.log
