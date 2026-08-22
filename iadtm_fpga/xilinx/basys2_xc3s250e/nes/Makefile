PROJECT     := fpga_top
PROJECT_DIR := syn
SHELL       := /bin/bash

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_ROOT              := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IADTM_IP_DIRECTORY      := $(abspath $(IADTM_ROOT)/iadtm_ip)
IADTM_FPGA_DIRECTORY    := $(abspath $(IADTM_ROOT)/iadtm_fpga)
IADTM_CONSOLE_DIR       := $(abspath $(IADTM_IP_DIRECTORY)/units/consoles/nes)

VERILATOR_USE_UVM       := 0

include $(abspath $(IADTM_FPGA_DIRECTORY)/inc/tools.mk)

QUARTUS     ?= $(QUARTUS_BIN)

verilator_pkg_first = $(filter %_pkg.sv,$(1)) $(filter-out %_pkg.sv,$(1))

FPGA_VERILATOR_SRCS := $(shell find \
	$(THIS_MAKEFILE_DIRECTORY)/hdl \
	$(IADTM_CONSOLE_DIR)/hdl \
	$(IADTM_CONSOLE_DIR)/hvl \
	$(IADTM_IP_DIRECTORY)/units/ahb \
	$(IADTM_IP_DIRECTORY)/units/apb \
	$(IADTM_IP_DIRECTORY)/units/axim \
	$(IADTM_IP_DIRECTORY)/units/basic_combinational_logic \
	$(IADTM_IP_DIRECTORY)/units/cpu/mos_6502 \
	$(IADTM_IP_DIRECTORY)/units/display \
	$(IADTM_IP_DIRECTORY)/units/math \
	$(IADTM_IP_DIRECTORY)/units/peripheral \
	-type f -path '*/hdl/*.sv' | sort; \
	echo $(THIS_MAKEFILE_DIRECTORY)/hvl/fpga_top_tb.sv)
FPGA_VERILATOR_HDL_SRCS := $(filter-out %/hvl/%,$(FPGA_VERILATOR_SRCS))
FPGA_VERILATOR_HVL_SRCS := $(filter %/hvl/%,$(FPGA_VERILATOR_SRCS))

TOPS              := top
VERILOG_HDL_FILES := $(call verilator_pkg_first,$(FPGA_VERILATOR_HDL_SRCS))
VERILOG_HVL_FILES := $(call verilator_pkg_first,$(FPGA_VERILATOR_HVL_SRCS))
VERILOG_INCLUDE   := $(sort $(dir $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)))

VERILATOR_BIN     := $(VERILATOR)
VERILATOR         := env CXX=clang++ LINK=clang++ CXXFLAGS=-std=c++20 $(VERILATOR_BIN) --compiler clang -MAKEFLAGS 'CXX=clang++ LINK=clang++ CXXFLAGS=-std=c++20'
VERILATOR_CFLAGS  := -std=c++20
VERILATOR_UVM_INC :=
VERILATOR_UVM_PKG :=
VERILATOR_DIRECT  := env VERILATOR_ROOT="$(VERILATOR_HOME)/share/verilator" CXX=clang++ LINK=clang++ CXXFLAGS=-std=c++20 $(VERILATOR_HOME)/share/verilator/bin/verilator_bin --compiler clang

QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_PGM := $(QUARTUS)/quartus_pgm
QUARTUS_EDA := $(QUARTUS)/quartus_eda

CABLE       ?= USB-Blaster [5-2]
SOF_FILE    := $(PROJECT_DIR)/output_files/$(PROJECT).sof

PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf
NES_ROM ?=
NES_ROM_GEN := $(IADTM_CONSOLE_DIR)/sw/nes_tools/nes_nrom_to_svh.py
NES_ROM_OUT := $(IADTM_CONSOLE_DIR)/hdl/nes_prg_rom_data.svh
NES_ROM_MANIFEST := $(IADTM_CONSOLE_DIR)/sw/out/nes_rom_manifest.txt
NES_SRC ?=
NES_SRC_OUT ?= $(IADTM_CONSOLE_DIR)/sw/out/compiled.nes
NES_HELLO_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/hello_nes.c
NES_HELLO_ROM := $(IADTM_CONSOLE_DIR)/sw/out/hello_nes.nes
NES_COLOR_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/color_tiles.s
NES_COLOR_ROM := $(IADTM_CONSOLE_DIR)/sw/out/color_tiles.nes
NES_BOUNCE_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/bounce_ball.s
NES_BOUNCE_ROM := $(IADTM_CONSOLE_DIR)/sw/out/bounce_ball.nes
NES_PUBLIC_DOMAIN_ROM := syn/public_domain_smoke.nes
NES_SMOKE_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/smoke_progress.s
NES_SMOKE_ROM := $(IADTM_CONSOLE_DIR)/sw/out/smoke_progress.nes
NES_SIM_PPM := $(IADTM_CONSOLE_DIR)/sw/out/nes_frame.ppm
NES_SIM_PNG := $(IADTM_CONSOLE_DIR)/sw/out/nes_frame.png
NES_VIDEO_CYCLES ?= 6000000
NES_SMOKE_CYCLES ?= 1200000
NES_COMPAT_CYCLES ?= 1200000
NES_EXTRA_COMPAT_ROMS ?=
NES_PARITY_CYCLES ?= 6000000
NES_PARITY_TRACE := $(IADTM_CONSOLE_DIR)/hvl/reference/smoke_progress_fetch.trace
NES_PPM_TO_PNG := $(IADTM_CONSOLE_DIR)/sw/nes_tools/ppm_to_png.py
NES_SIM_TB := $(IADTM_CONSOLE_DIR)/hvl/nes_fpga_rom_tb.sv
NES_SIM_WORKDIR := .nes_sim_tmp
NES_PREPARE_SIM_SRCS := $(IADTM_CONSOLE_DIR)/sw/nes_tools/prepare_nes_verilator_sources.py
NES_CPU_HDL_SRCS := $(shell find $(IADTM_IP_DIRECTORY)/units/cpu/mos_6502 -type f -path '*/hdl/*.sv' | sort)
NES_MATH_HDL_SRCS := $(shell find $(IADTM_IP_DIRECTORY)/units/math/fixed_point -type f -path '*/hdl/*.sv' | sort)

.PHONY: all build synth synth_check fit asm sta bit program sim quartus_sim clean help \
	quartus_all quartus_smoke \
	verilator_lint verilator_compile verilator_sim verilator_vcd verilator_all verilator_smoke \
	nes_build nes_from_src nes_hello nes_color nes_color_video nes_bounce nes_bounce_video nes_level_a nes_level_a_plus nes_level_b nes_level_c nes_level_c_plus nes_level_d nes_level_d_plus nes_level_e nes_level_f nes_level_g nes_level_h nes_level_i nes_level_j nes_level_k nes_level_l nes_level_m nes_level_n nes_level_o nes_level_p nes_level_p_plus nes_compat_check nes_trace_parity_check nes_joypad_check nes_oam_check nes_oam_dma_check nes_dmc_dma_check nes_interrupt_check nes_ppu_regs_check nes_ppu_timing_check nes_rom nes_ci nes_sim nes_sim_smoke nes_sim_video nes_sprite_check nes_audio_check

all: quartus_all

build: quartus_all

quartus_all: bit

quartus_smoke: synth fit asm sta

synth: $(PROJECT_FILE)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

synth_check: $(PROJECT_FILE)
	$(QUARTUS_MAP) --analysis_and_elaboration \
	    --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

fit: $(PROJECT_FILE)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

asm: $(PROJECT_FILE)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

sta: $(PROJECT_FILE)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

bit: $(PROJECT_FILE)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

program: $(SOF_FILE)
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG \
	    --operation="p;$(SOF_FILE)"

sim: quartus_sim

quartus_sim:
	@echo "Quartus 18 native simulator is not usable in this install (quartus_sim internal error)."
	@echo "Generating simulation collateral for external simulators (ModelSim/Questa)."
	$(QUARTUS_EDA) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT) \
	    --simulation --tool=modelsim --format=verilog

verilator_lint: .verilator_fpga.lint.timestamp

.verilator_fpga.lint.timestamp: display_design_information
	set -o pipefail; \
	$(VERILATOR) \
		--lint-only \
		--Wall \
		-Wno-fatal \
		-sv \
		$(VERILATOR_TIMING) \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		$(VERILATOR_DEFINES) \
		--top-module top_tb \
		$(VERILOG_HDL_FILES) \
		$(VERILOG_HVL_FILES) \
		2>&1 | tee top_verilator_lint.log
	touch $@

verilator_compile: .verilator.compile.timestamp

verilator_sim: .verilator.simulate.timestamp

verilator_vcd: .verilator.compile.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		./obj_dir_$(top)/V$(top)_tb +vcd +vcdfile=$(top)_tb.vcd | tee $(top)_verilator_vcd.log; \
		echo "INFO: wrote $(top)_tb.vcd"; \
	)

verilator_all: .verilator.simulate.timestamp

verilator_smoke: verilator_lint verilator_sim

nes_build:
	@if [[ -z "$(NES_SRC)" ]]; then \
		echo "ERROR: set NES_SRC=/path/to/program.c or /path/to/program.s"; \
		exit 2; \
	fi
	@mkdir -p "$(dir $(NES_SRC_OUT))"
	cl65 -t nes -O -o "$(NES_SRC_OUT)" "$(NES_SRC)"
	@echo "Built NES ROM: $(NES_SRC_OUT)"

nes_from_src: nes_build
	$(MAKE) nes_rom NES_ROM="$(abspath $(NES_SRC_OUT))"

nes_hello:
	$(MAKE) nes_from_src NES_SRC="$(NES_HELLO_SRC)" NES_SRC_OUT="$(NES_HELLO_ROM)"

nes_color:
	$(MAKE) nes_from_src NES_SRC="$(NES_COLOR_SRC)" NES_SRC_OUT="$(NES_COLOR_ROM)"

nes_color_video: nes_color
	$(MAKE) nes_sim_video NES_ROM="$(abspath $(NES_COLOR_ROM))"

nes_bounce:
	$(MAKE) nes_from_src NES_SRC="$(NES_BOUNCE_SRC)" NES_SRC_OUT="$(NES_BOUNCE_ROM)"

nes_bounce_video: nes_bounce
	$(MAKE) nes_sim_video NES_ROM="$(abspath $(NES_BOUNCE_ROM))"

nes_level_a:
	$(MAKE) nes_sim_smoke
	$(MAKE) nes_sim_video
	$(MAKE) nes_bounce_video

nes_level_a_plus:
	$(MAKE) nes_level_a
	$(MAKE) nes_ppu_regs_check

nes_ppu_regs_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_ppu_regs_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_ppu_regs_tb.sv
	./obj_dir/Vnes_ppu_regs_tb

nes_level_b:
	$(MAKE) nes_level_a_plus

nes_level_f:
	$(MAKE) nes_level_e
	$(MAKE) nes_color_video
	$(MAKE) nes_bounce_video

nes_joypad_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_joypad_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_joypad_tb.sv
	./obj_dir/Vnes_joypad_tb

nes_level_c:
	$(MAKE) nes_level_b
	$(MAKE) nes_joypad_check

nes_level_c_plus:
	$(MAKE) nes_level_c
	$(MAKE) nes_oam_check

nes_oam_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_oam_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_oam_tb.sv
	./obj_dir/Vnes_oam_tb

nes_level_d:
	$(MAKE) nes_level_c_plus

nes_level_d_plus:
	$(MAKE) nes_level_d
	$(MAKE) nes_sprite_check

nes_sprite_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_sprite_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_sprite_tb.sv
	./obj_dir/Vnes_sprite_tb

nes_level_e:
	$(MAKE) nes_level_d
	$(MAKE) nes_sprite_check

nes_level_g:
	$(MAKE) nes_level_e
	$(MAKE) nes_sprite_check

nes_level_h:
	$(MAKE) nes_level_g
	$(MAKE) nes_audio_check

nes_level_i:
	$(MAKE) nes_level_h
	$(MAKE) nes_color_video

nes_ppu_timing_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_ppu_timing_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_ppu_timing_tb.sv
	./obj_dir/Vnes_ppu_timing_tb

nes_level_j:
	$(MAKE) nes_level_i
	$(MAKE) nes_ppu_timing_check

nes_level_k:
	$(MAKE) nes_level_j
	$(MAKE) nes_sprite_check

nes_level_l:
	$(MAKE) nes_level_k
	$(MAKE) nes_audio_check

nes_level_m:
	$(MAKE) nes_level_l
	$(MAKE) nes_oam_dma_check
	$(MAKE) nes_dmc_dma_check

nes_level_n:
	$(MAKE) nes_level_m
	$(MAKE) nes_interrupt_check

nes_interrupt_check:
	@mkdir -p "$(NES_SIM_WORKDIR)"
	python3 "$(NES_PREPARE_SIM_SRCS)" \
		--src-root "$(IADTM_CONSOLE_DIR)" \
		--rom-svh "$(NES_ROM_OUT)" \
		--workdir "$(CURDIR)/$(NES_SIM_WORKDIR)"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_interrupt_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		"$(NES_SIM_WORKDIR)/nes_prg_rom.sv" \
		"$(NES_SIM_WORKDIR)/nes_cpu_map.sv" \
		"$(NES_SIM_WORKDIR)/nes_ppu_regs.sv" \
		$(IADTM_CONSOLE_DIR)/hvl/nes_interrupt_tb.sv
	./obj_dir/Vnes_interrupt_tb

nes_level_o:
	$(MAKE) nes_level_n
	$(MAKE) nes_compat_check

nes_compat_check: nes_hello nes_color nes_bounce
	@set -e; \
	trap '$(MAKE) nes_rom NES_ROM="$(abspath $(NES_BOUNCE_ROM))" >/dev/null' EXIT; \
	for rom in "$(abspath $(NES_HELLO_ROM))" \
	           "$(abspath $(NES_COLOR_ROM))" \
	           "$(abspath $(NES_PUBLIC_DOMAIN_ROM))" \
	           "$(abspath $(NES_BOUNCE_ROM))" \
	           $(NES_EXTRA_COMPAT_ROMS); do \
		if [[ ! -f "$$rom" ]]; then \
			echo "ERROR: compatibility ROM not found: $$rom"; \
			exit 2; \
		fi; \
		echo "INFO: Level O compatibility check: $$rom"; \
		$(MAKE) nes_sim NES_ROM="$$rom" \
			NES_SIM_ARGS="+sim_cycles=$(NES_COMPAT_CYCLES) +min_unique_fetches=6 +require_pc_progress=1"; \
	done

nes_level_p:
	$(MAKE) nes_level_o
	$(MAKE) nes_trace_parity_check

nes_trace_parity_check:
	@mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	cl65 -t nes -O -o "$(NES_SMOKE_ROM)" "$(NES_SMOKE_SRC)"
	@set -e; \
	trap '$(MAKE) nes_rom NES_ROM="$(abspath $(NES_BOUNCE_ROM))" >/dev/null' EXIT; \
	$(MAKE) nes_sim NES_ROM="$(abspath $(NES_SMOKE_ROM))" \
		NES_SIM_ARGS="+sim_cycles=$(NES_PARITY_CYCLES) +min_unique_fetches=6 +require_pc_progress=1 +require_ram_write_check=1 +expected_write_addr=0002 +expected_write_data=5A +min_fetches=500000 +min_bus_writes=100000 +reference_trace=$(abspath $(NES_PARITY_TRACE)) +reference_trace_entries=64"

nes_oam_dma_check:
	@mkdir -p "$(NES_SIM_WORKDIR)"
	python3 "$(NES_PREPARE_SIM_SRCS)" \
		--src-root "$(IADTM_CONSOLE_DIR)" \
		--rom-svh "$(NES_ROM_OUT)" \
		--workdir "$(CURDIR)/$(NES_SIM_WORKDIR)"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_oam_dma_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		"$(NES_SIM_WORKDIR)/nes_prg_rom.sv" \
		"$(NES_SIM_WORKDIR)/nes_cpu_map.sv" \
		"$(NES_SIM_WORKDIR)/nes_ppu_regs.sv" \
		$(IADTM_CONSOLE_DIR)/hvl/nes_oam_dma_tb.sv
	./obj_dir/Vnes_oam_dma_tb

nes_dmc_dma_check:
	@mkdir -p "$(NES_SIM_WORKDIR)"
	python3 "$(NES_PREPARE_SIM_SRCS)" \
		--src-root "$(IADTM_CONSOLE_DIR)" \
		--rom-svh "$(NES_ROM_OUT)" \
		--workdir "$(CURDIR)/$(NES_SIM_WORKDIR)"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_dmc_dma_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		"$(NES_SIM_WORKDIR)/nes_prg_rom.sv" \
		"$(NES_SIM_WORKDIR)/nes_cpu_map.sv" \
		"$(NES_SIM_WORKDIR)/nes_ppu_regs.sv" \
		$(IADTM_CONSOLE_DIR)/hvl/nes_dmc_dma_tb.sv
	./obj_dir/Vnes_dmc_dma_tb

nes_audio_check:
	@mkdir -p "$(NES_SIM_WORKDIR)"
	python3 "$(NES_PREPARE_SIM_SRCS)" \
		--src-root "$(IADTM_CONSOLE_DIR)" \
		--rom-svh "$(NES_ROM_OUT)" \
		--workdir "$(CURDIR)/$(NES_SIM_WORKDIR)"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_apu_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		"$(NES_SIM_WORKDIR)/nes_prg_rom.sv" \
		"$(NES_SIM_WORKDIR)/nes_cpu_map.sv" \
		"$(NES_SIM_WORKDIR)/nes_ppu_regs.sv" \
		$(IADTM_CONSOLE_DIR)/hvl/nes_apu_tb.sv
	./obj_dir/Vnes_apu_tb

nes_level_p_plus:
	$(MAKE) nes_level_e
	$(MAKE) nes_bounce
	@if [[ -x "$(QUARTUS_MAP)" ]]; then \
		$(MAKE) nes_ci NES_ROM="$(abspath $(NES_BOUNCE_ROM))"; \
	else \
		echo "WARN: Quartus not available at $(QUARTUS_MAP); skipping nes_ci"; \
	fi

nes_rom:
	@if [[ -z "$(NES_ROM)" ]]; then \
		echo "ERROR: set NES_ROM=/path/to/rom.nes"; \
		exit 2; \
	fi
	python3 $(NES_ROM_GEN) "$(NES_ROM)" \
		--output "$(NES_ROM_OUT)" \
		--manifest "$(NES_ROM_MANIFEST)"

nes_ci: nes_rom
	@grep -q '^mapper=0$$' "$(NES_ROM_MANIFEST)" || { echo "ERROR: manifest mapper is not 0"; exit 2; }
	@grep -q '^reset_vector=0x' "$(NES_ROM_MANIFEST)" || { echo "ERROR: manifest missing reset vector"; exit 2; }
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	@echo "NES CI summary:"
	@grep -E '^(source_file|mapper|prg_banks|chr_banks|prg_sha256|nmi_vector|reset_vector|irq_vector)=' "$(NES_ROM_MANIFEST)"

nes_sim:
	@if [[ -n "$(NES_ROM)" ]]; then \
		$(MAKE) nes_rom NES_ROM="$(NES_ROM)"; \
	else \
		$(MAKE) nes_hello; \
	fi
	@mkdir -p "$(NES_SIM_WORKDIR)"
	python3 "$(NES_PREPARE_SIM_SRCS)" \
		--src-root "$(IADTM_CONSOLE_DIR)" \
		--rom-svh "$(NES_ROM_OUT)" \
		--workdir "$(CURDIR)/$(NES_SIM_WORKDIR)"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_fpga_rom_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		"$(NES_SIM_TB)" \
		$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
		"$(NES_SIM_WORKDIR)/nes_prg_rom.sv" \
		"$(NES_SIM_WORKDIR)/nes_cpu_map.sv" \
		"$(NES_SIM_WORKDIR)/nes_ppu_regs.sv" \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		"$(NES_SIM_WORKDIR)/nes_vga_bg_test.sv" \
		$(NES_CPU_HDL_SRCS) \
		$(NES_MATH_HDL_SRCS)
	@NES_RESET_VEC=$$(sed -n 's/^reset_vector=0x//p' "$(NES_ROM_MANIFEST)" | head -n1); \
	if [[ -z "$$NES_RESET_VEC" ]]; then \
		echo "ERROR: could not parse reset_vector from $(NES_ROM_MANIFEST)"; \
		exit 2; \
	fi; \
	echo "INFO: expected reset vector 0x$$NES_RESET_VEC"; \
	./obj_dir/Vnes_fpga_rom_tb +expected_reset_vector=$$NES_RESET_VEC +bmp_file=$(NES_SIM_PPM) $(NES_SIM_ARGS)

# nes_sim_smoke: compile deterministic smoke ROM and assert
# reset-vector fetch, PC progress, and known RAM write behavior.
nes_sim_smoke:
	@mkdir -p $(IADTM_CONSOLE_DIR)/sw/out "$(NES_SIM_WORKDIR)"
	cl65 -t nes -O -o "$(NES_SMOKE_ROM)" "$(NES_SMOKE_SRC)"
	$(MAKE) nes_rom NES_ROM="$(abspath $(NES_SMOKE_ROM))"
	python3 "$(NES_PREPARE_SIM_SRCS)" \
		--src-root "$(IADTM_CONSOLE_DIR)" \
		--rom-svh "$(NES_ROM_OUT)" \
		--workdir "$(CURDIR)/$(NES_SIM_WORKDIR)"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_fpga_rom_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		"$(NES_SIM_TB)" \
		$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
		"$(NES_SIM_WORKDIR)/nes_prg_rom.sv" \
		"$(NES_SIM_WORKDIR)/nes_cpu_map.sv" \
		"$(NES_SIM_WORKDIR)/nes_ppu_regs.sv" \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		"$(NES_SIM_WORKDIR)/nes_vga_bg_test.sv" \
		$(NES_CPU_HDL_SRCS) \
		$(NES_MATH_HDL_SRCS)
	@NES_RESET_VEC=$$(sed -n 's/^reset_vector=0x//p' "$(NES_ROM_MANIFEST)" | head -n1); \
	if [[ -z "$$NES_RESET_VEC" ]]; then \
		echo "ERROR: could not parse reset_vector from $(NES_ROM_MANIFEST)"; \
		exit 2; \
	fi; \
	echo "INFO: running NES smoke sim ($(NES_SMOKE_CYCLES) cycles)"; \
	./obj_dir/Vnes_fpga_rom_tb \
		+expected_reset_vector=$$NES_RESET_VEC \
		+sim_cycles=$(NES_SMOKE_CYCLES) \
		+bmp_file=$(NES_SIM_PPM) \
		+min_unique_fetches=6 \
		+require_pc_progress=1 \
		+require_ram_write_check=1 \
		+expected_write_addr=0002 \
		+expected_write_data=5A

# nes_sim_video: build the color_tiles demo ROM (or NES_ROM if supplied),
# run simulation with the direct pixel-capture BFM (no VCD needed),
# then convert the output PPM to PNG with Python.
nes_sim_video:
	@if [[ -n "$(NES_ROM)" ]]; then \
		$(MAKE) nes_rom NES_ROM="$(NES_ROM)"; \
	else \
		mkdir -p $(IADTM_CONSOLE_DIR)/sw/out; \
		cl65 -t nes -O -o "$(NES_COLOR_ROM)" "$(NES_COLOR_SRC)"; \
		$(MAKE) nes_rom NES_ROM="$(abspath $(NES_COLOR_ROM))"; \
	fi
	@mkdir -p "$(NES_SIM_WORKDIR)" "$(dir $(NES_SIM_PPM))"
	python3 "$(NES_PREPARE_SIM_SRCS)" \
		--src-root "$(IADTM_CONSOLE_DIR)" \
		--rom-svh "$(NES_ROM_OUT)" \
		--workdir "$(CURDIR)/$(NES_SIM_WORKDIR)"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_fpga_rom_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		"$(NES_SIM_TB)" \
		$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
		"$(NES_SIM_WORKDIR)/nes_prg_rom.sv" \
		"$(NES_SIM_WORKDIR)/nes_cpu_map.sv" \
		"$(NES_SIM_WORKDIR)/nes_ppu_regs.sv" \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		"$(NES_SIM_WORKDIR)/nes_vga_bg_test.sv" \
		$(NES_CPU_HDL_SRCS) \
		$(NES_MATH_HDL_SRCS)
	@NES_RESET_VEC=$$(sed -n 's/^reset_vector=0x//p' "$(NES_ROM_MANIFEST)" | head -n1); \
	echo "INFO: running NES video sim ($(NES_VIDEO_CYCLES) cycles, BFM capture)"; \
	./obj_dir/Vnes_fpga_rom_tb \
		+expected_reset_vector=$$NES_RESET_VEC \
		+sim_cycles=$(NES_VIDEO_CYCLES) \
		+bmp_file=$(NES_SIM_PPM) \
		+capture_frame=1
	python3 "$(NES_PPM_TO_PNG)" "$(NES_SIM_PPM)" "$(NES_SIM_PNG)"
	@echo "INFO: frame PNG written to $(NES_SIM_PNG)"

clean:
	rm -rf $(PROJECT_DIR)/db
	rm -rf $(PROJECT_DIR)/incremental_db
	rm -rf $(PROJECT_DIR)/output_files
	rm -f  $(PROJECT_DIR)/*.rpt
	rm -f  $(PROJECT_DIR)/*.smsg
	rm -f  *.log *.timestamp
	rm -rf obj_dir obj_dir_*
	rm -rf $(NES_SIM_WORKDIR)
	rm -f  $(NES_SIM_PPM) $(NES_SIM_PNG)
	rm -f  V*_tb V*_tb.exe
help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make quartus_all      - run the full Quartus compile pipeline' \
	  '  make quartus_smoke    - run Quartus synth -> fit -> asm -> sta' \
	  '  make synth            - run Analysis & Synthesis (quartus_map)' \
	  '  make synth_check      - run bounded Quartus analysis and elaboration' \
	  '  make fit              - run Fitter / place-and-route (quartus_fit)' \
	  '  make asm              - run Assembler / generate .sof (quartus_asm)' \
	  '  make sta              - run Static Timing Analysis (quartus_sta)' \
	  '  make bit              - full compile: synth -> fit -> asm -> sta' \
		  '  make sim              - generate Quartus simulation files for Questa/ModelSim' \
		  '  make quartus_sim      - generate external simulator collateral (no native Quartus sim run)' \
	  '  make verilator_lint   - run Verilator lint over top_tb' \
	  '  make verilator_compile- build Verilator simulation binary' \
	  '  make verilator_sim    - compile and run Verilator simulation' \
	  '  make verilator_vcd    - run Verilator simulation and dump VCD (top_tb.vcd)' \
	  '  make verilator_smoke  - lint then compile+run simulation' \
	  '  make nes_build NES_SRC=/path/to/src.[c|s] [NES_SRC_OUT=$(IADTM_CONSOLE_DIR)/sw/out/compiled.nes] - build NES ROM with cc65' \
	  '  make nes_from_src NES_SRC=/path/to/src.[c|s] - build NES ROM then generate $(IADTM_CONSOLE_DIR)/hdl/nes_prg_rom_data.svh' \
	  '  make nes_hello        - build $(IADTM_CONSOLE_DIR)/sw/nes_examples/hello_nes.c and generate $(IADTM_CONSOLE_DIR)/hdl/nes_prg_rom_data.svh' \
	  '  make nes_bounce       - build $(IADTM_CONSOLE_DIR)/sw/nes_examples/bounce_ball.s and generate $(IADTM_CONSOLE_DIR)/hdl/nes_prg_rom_data.svh' \
	  '  make nes_bounce_video - run nes_sim_video using the bounce_ball demo ROM' \
	  '  make nes_level_a      - run Level A gate: smoke + color video + bounce video' \
	  '  make nes_level_a_plus - run Level A plus directed PPU register behavior checks' \
	  '  make nes_ppu_regs_check - run directed unit checks for $2000-$2007 register semantics' \
	  '  make nes_level_b      - run Level A plus directed PPU register behavior checks' \
	  '  make nes_joypad_check - run directed joypad serial interface checks (strobe/latch/shift)' \
	  '  make nes_level_c      - run Level B plus directed joypad behavior checks' \
	  '  make nes_level_c_plus - run Level C plus directed OAM register behavior checks' \
	  '  make nes_oam_check    - run directed OAMADDR/OAMDATA register checks' \
	  '  make nes_level_d      - run Level C plus directed OAM register checks' \
	  '  make nes_level_d_plus - run Level D plus staged sprite visibility checks' \
	  '  make nes_sprite_check - run staged sprite visibility checks' \
	  '  make nes_level_e      - run Level D plus staged sprite visibility checks' \
	  '  make nes_level_f      - run Level E plus real background pipeline checks' \
	  '  make nes_level_g      - run Level E plus staged sprite visibility checks' \
	  '  make nes_level_h      - run Level G plus APU/audio checks' \
	  '  make nes_level_i      - run Level H plus CHR-backed cartridge video checks' \
	  '  make nes_ppu_timing_check - run directed loopy-scroll and fine-X timing checks' \
	  '  make nes_level_j      - run Level I plus directed PPU timing checks' \
	  '  make nes_level_k      - run Level J plus pattern-backed sprite parity checks' \
	  '  make nes_level_l      - run Level K plus frame-sequenced APU behavior checks' \
	  '  make nes_level_m      - run Level L plus OAM and DMC DMA checks' \
	  '  make nes_level_n      - run Level M plus CPU/PPU/APU interrupt checks' \
	  '  make nes_interrupt_check - run directed frame IRQ, DMC IRQ, and PPU NMI checks' \
	  '  make nes_level_o      - run Level N plus the mapper-0 compatibility ROM suite' \
	  '  make nes_compat_check - test local and optional external NROMs for boot progress and VGA activity' \
	  '  make nes_level_p      - run Level O plus golden fetch-trace and long-run parity checks' \
	  '  make nes_trace_parity_check - compare smoke ROM fetches to the golden trace during a long run' \
	  '  make nes_oam_dma_check- run directed OAM DMA transfer and stall checks' \
	  '  make nes_dmc_dma_check- run directed DMC fetch, stall, and open-bus checks' \
	  '  make nes_level_p_plus - run compatibility-focused regression checks plus ROM/Quartus validation' \
	  '  make nes_rom NES_ROM=/path/to/rom.nes - generate $(IADTM_CONSOLE_DIR)/hdl/nes_prg_rom_data.svh and $(IADTM_CONSOLE_DIR)/sw/out/nes_rom_manifest.txt' \
	  '  make nes_sim [NES_ROM=/path/to/rom.nes] - build/embed ROM and run NES-focused Verilator simulation' \
	  '  make nes_sim_smoke    - deterministic smoke ROM: reset vector + PC progress + RAM write checks' \
	  '  make nes_sim_video [NES_ROM=/path/to/rom.nes] [NES_VIDEO_CYCLES=N] - run simulation with VCD capture and render first VGA frame to PNG' \
	  '  make nes_ci NES_ROM=/path/to/rom.nes - nes_rom + quartus map/fit/asm/sta + manifest checks' \
	  '  make clean            - remove Quartus and Verilator artifacts' \
	  '' \
	  'Variables:' \
	  '  QUARTUS=/path/to/quartus/bin' \
	  '  NES_SRC=/path/to/src.[c|s]' \
	  '  NES_SRC_OUT=$(IADTM_CONSOLE_DIR)/sw/out/compiled.nes'
