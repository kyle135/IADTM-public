# Author: Kyle D. Gilsdorf
SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := consoles
UNIT_NAME := snes
TOPS :=
# Target device: Cyclone IV GX 150.
ALTERA_SYNTH_DEVICE := EP4CGX150DF31I7

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
# The system benches run the 5A22 and SPC700 cores, so their files are on the list too.
include $(IADTM_IP_DIRECTORY)/units/cpu/ricoh_5a22/inc/ricoh_5a22_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/cpu/sony_spc700/inc/sony_spc700_filelist.mk
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/inc/snes_filelist.mk)

VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))

# The benches run from the *_check targets; verilator_all runs `check` (VER-059).
VERILATOR_ALL_TARGETS := check
verilator_all: $(VERILATOR_ALL_TARGETS)

clean: clean_global

# $(call snes_bench,<top module>) builds and runs one standalone bench.
# ccache can return an object built against an older class layout (it treats precompiled
# headers loosely); the mismatch corrupts memory at start-up. Always compile these benches.
export CCACHE_DISABLE := 1

define snes_bench
	$(VERILATOR) --binary --sv --timing --top-module $(1) \
	    -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir /tmp/$(1) -o sim $(VERILOG_HDL_FILES) $(SNES_HVL_DIRECTORY)/$(1).sv
	/tmp/$(1)/sim
endef

muldiv_check:
	$(call snes_bench,snes_muldiv_tb)

timing_check:
	$(call snes_bench,snes_timing_tb)

joypad_check:
	$(call snes_bench,snes_joypad_tb)

cart_map_check:
	$(call snes_bench,snes_cart_map_tb)

clkdiv_check:
	$(call snes_bench,snes_clkdiv_tb)

bbus_check:
	$(call snes_bench,snes_bbus_tb)

apu_check:
	$(call snes_bench,snes_apu_tb)

dsp_check:
	$(call snes_bench,snes_dsp_tb)

# Sample-by-sample against SPC_DSP from snes_spc 0.9.0 (LGPL, not stored here), DSP_SEEDS random
# stimuli of DSP_SAMPLES samples each. SNES_SPC is the directory holding SPC_DSP.cpp.
DSP_SEEDS   ?= 1 2 3 4 5 6 7 8
DSP_SAMPLES ?= 16000
DSP_REF_DIR ?= /tmp/snes_dsp_ref
dsp_ref_check:
	@test -n "$(SNES_SPC)" || (echo "usage: make dsp_ref_check SNES_SPC=<snes_spc source dir>"; exit 2)
	mkdir -p $(DSP_REF_DIR)
	g++ -std=gnu++11 -O1 -w -I$(SNES_SPC) sw/dsp_ref.cpp $(SNES_SPC)/SPC_DSP.cpp -o $(DSP_REF_DIR)/dsp_ref
	$(VERILATOR) --binary --sv --timing --top-module snes_dsp_ref_tb -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD \
	    -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir $(DSP_REF_DIR)/obj -o sim $(VERILOG_HDL_FILES) $(SNES_HVL_DIRECTORY)/snes_dsp_ref_tb.sv
	@set -e; for seed in $(DSP_SEEDS); do \
	    python3 sw/dsp_stim_gen.py $$seed $(DSP_SAMPLES) > $(DSP_REF_DIR)/stim_$$seed.txt; \
	    $(DSP_REF_DIR)/dsp_ref $(DSP_REF_DIR)/stim_$$seed.txt > $(DSP_REF_DIR)/gold_$$seed.txt; \
	    echo "seed $$seed:"; \
	    $(DSP_REF_DIR)/obj/sim +STIM=$(DSP_REF_DIR)/stim_$$seed.txt +GOLD=$(DSP_REF_DIR)/gold_$$seed.txt; \
	done

output_check:
	$(call snes_bench,snes_output_tb)

hdma_check:
	$(call snes_bench,snes_hdma_tb)

# The renderer against sw/ppu_model.py: every dot of random scenes in each mode.
PPU_SEEDS  ?= 1 2 3
PPU_FRAMES ?= 8
PPU_REF_DIR ?= /tmp/snes_ppu_render_tb
ppu_render_check:
	mkdir -p $(PPU_REF_DIR)
	$(VERILATOR) --binary --sv --timing --top-module snes_ppu_render_tb -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD \
	    -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir $(PPU_REF_DIR)/obj -o sim $(VERILOG_HDL_FILES) $(SNES_HVL_DIRECTORY)/snes_ppu_render_tb.sv
	@set -eo pipefail; for seed in $(PPU_SEEDS); do \
	    python3 sw/ppu_model.py $$seed $(PPU_FRAMES) $(PPU_REF_DIR)/stim_$$seed.txt $(PPU_REF_DIR)/gold_$$seed.txt; \
	    $(PPU_REF_DIR)/obj/sim +STIM=$(PPU_REF_DIR)/stim_$$seed.txt +GOLD=$(PPU_REF_DIR)/gold_$$seed.txt | grep -v '^frame' ; \
	done
	python3 sw/ppu_model.py 1 2 $(PPU_REF_DIR)/stim_s.txt $(PPU_REF_DIR)/gold_s.txt --stress
	set -o pipefail; $(PPU_REF_DIR)/obj/sim +STIM=$(PPU_REF_DIR)/stim_s.txt +GOLD=$(PPU_REF_DIR)/gold_s.txt +EXPECT_OVERRUN | grep -v '^frame'

ppu_check:
	$(call snes_bench,snes_ppu_tb)

ppu_sys_check:
	$(call snes_bench,snes_ppu_sys_tb)

dma_check:
	$(call snes_bench,snes_dma_tb)

cpu_io_check:
	$(call snes_bench,snes_cpu_io_tb)

snes_check:
	$(call snes_bench,snes_tb)

# Third-party LoROM image (not stored here), e.g. cputest-basic.sfc from gilyon/snes-tests.
rom_check:
	@test -n "$(SNES_ROM)" || { echo "usage: make rom_check SNES_ROM=<path to .sfc>"; exit 2; }
	$(VERILATOR) --binary --sv --timing --top-module snes_rom_tb -O3 --x-assign fast \
	    -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir /tmp/snes_rom_tb -o sim $(VERILOG_HDL_FILES) $(SNES_HVL_DIRECTORY)/snes_rom_tb.sv
	/tmp/snes_rom_tb/sim +ROM=$(abspath $(SNES_ROM))

lint:
	$(foreach m,muldiv timing joypad clkdiv dma bbus ppu vga_out audio_sdm joy_pins dsp apu cpu_io,$(VERILATOR) --lint-only -Wall $(addprefix -I,$(VERILOG_INCLUDE)) --top-module snes_$(m) $(VERILOG_HDL_FILES);)
	$(VERILATOR) --lint-only -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -Wno-UNOPTFLAT --top-module snes $(VERILOG_HDL_FILES)

check: lint muldiv_check timing_check joypad_check cart_map_check clkdiv_check dma_check bbus_check ppu_check ppu_render_check hdma_check output_check dsp_check apu_check cpu_io_check snes_check ppu_sys_check

# Quartus map+fit+sta of each block on the EP4CGX150DF31I7 (needs Quartus 18.0).
quartus_check:
	bash sw/quartus_fit.sh

.PHONY: clean lint muldiv_check timing_check joypad_check cart_map_check clkdiv_check dma_check bbus_check ppu_check ppu_render_check output_check hdma_check dsp_check dsp_ref_check apu_check ppu_sys_check cpu_io_check snes_check check rom_check quartus_check
