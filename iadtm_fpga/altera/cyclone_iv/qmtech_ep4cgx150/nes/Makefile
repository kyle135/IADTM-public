# Author: Kyle D. Gilsdorf
SHELL       := /bin/bash

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_ROOT              := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../../..)
IADTM_IP_DIRECTORY      := $(abspath $(IADTM_ROOT)/iadtm_ip)
IADTM_FPGA_DIRECTORY    := $(abspath $(IADTM_ROOT)/iadtm_fpga)
IADTM_CONSOLE_DIR       := $(abspath $(IADTM_IP_DIRECTORY)/units/consoles/nes)


include $(abspath $(IADTM_FPGA_DIRECTORY)/inc/tools.mk)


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

NES_ROM ?=
NES_SAVE_FILE ?=
NES_ROM_GEN := $(IADTM_CONSOLE_DIR)/sw/nes_tools/nes_ines_to_cart.py
NES_SAVE_TOOL := $(IADTM_CONSOLE_DIR)/sw/nes_tools/nes_save_ram.py
NES_ROM_OUT := $(IADTM_CONSOLE_DIR)/hdl/nes_cart_data.svh
NES_ROM_MANIFEST := $(IADTM_CONSOLE_DIR)/sw/out/nes_rom_manifest.txt
VERILATOR_DIRECT ?= $(VERILATOR)
NES_SRC ?=
NES_SRC_OUT ?= $(IADTM_CONSOLE_DIR)/sw/out/compiled.nes
NES_HELLO_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/hello_nes.c
NES_HELLO_ROM := $(IADTM_CONSOLE_DIR)/sw/out/hello_nes.nes
NES_COLOR_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/color_tiles.s
NES_COLOR_ROM := $(IADTM_CONSOLE_DIR)/sw/out/color_tiles.nes
NES_BOUNCE_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/bounce_ball.s
NES_BOUNCE_ROM := $(IADTM_CONSOLE_DIR)/sw/out/bounce_ball.nes
NES_PUBLIC_DOMAIN_ROM := rom/public_domain_smoke.nes
NES_SMOKE_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/smoke_progress.s
NES_SMOKE_ROM := $(IADTM_CONSOLE_DIR)/sw/out/smoke_progress.nes
NES_MMC3_GATE_R_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/mmc3_gate_r.s
NES_MMC3_GATE_R_CFG := $(IADTM_CONSOLE_DIR)/sw/nes_examples/mmc3_gate_r.cfg
NES_MMC3_GATE_R_ROM := $(IADTM_CONSOLE_DIR)/sw/out/mmc3_gate_r.nes
NES_MMC2_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/mmc2_latch.s
NES_MMC2_CFG := $(IADTM_CONSOLE_DIR)/sw/nes_examples/mmc2_latch.cfg
NES_MMC2_ROM := $(IADTM_CONSOLE_DIR)/sw/out/mmc2_latch.nes
NES_MMC2_MANIFEST := $(IADTM_CONSOLE_DIR)/hvl/reference/mmc2_latch.manifest
NES_SIM_PPM := $(IADTM_CONSOLE_DIR)/sw/out/nes_frame.ppm
NES_SIM_PNG := $(IADTM_CONSOLE_DIR)/sw/out/nes_frame.png
NES_VIDEO_CYCLES ?= 6000000
NES_SMOKE_CYCLES ?= 1200000
NES_COMPAT_CYCLES ?= 1200000
NES_EXTRA_COMPAT_ROMS ?=
NES_PARITY_CYCLES ?= 6000000
NES_PARITY_TRACE := $(IADTM_CONSOLE_DIR)/hvl/reference/smoke_progress_fetch.trace
NES_GATE_W_STATE_TRACE := $(IADTM_CONSOLE_DIR)/hvl/reference/smoke_progress_state.trace
NES_GATE_W_MANIFEST := $(IADTM_CONSOLE_DIR)/hvl/reference/smoke_progress_state.manifest
NES_GATE_W_ENTRIES ?= 64
# Gate W golden event traces (CPU-cycle-stamped writes, mapper state and
# NMI/IRQ edges) and the Gate U audio window, one sample per cycle. The
# *_ARG variables select compare (default) or record; nes_gate_w_record
# overrides them.
NES_GATE_W_EVENT_TRACE := $(IADTM_CONSOLE_DIR)/hvl/reference/smoke_progress_events.trace
NES_MMC3_EVENT_TRACE := $(IADTM_CONSOLE_DIR)/hvl/reference/mmc3_gate_r_events.trace
NES_GATE_U_WINDOW_TRACE := $(IADTM_CONSOLE_DIR)/hvl/reference/gate_u_pulse_window.trace
NES_MMC3_EVENT_ARG ?= +event_trace=$(NES_MMC3_EVENT_TRACE)
NES_GATE_W_SYSTEM_SRC := $(IADTM_CONSOLE_DIR)/sw/nes_examples/gate_w_system.s
NES_GATE_W_SYSTEM_ROM := $(IADTM_CONSOLE_DIR)/sw/out/gate_w_system.nes
NES_GATE_W_SYSTEM_TRACE := $(IADTM_CONSOLE_DIR)/hvl/reference/gate_w_system_events.trace
NES_GATE_W_SYSTEM_MANIFEST := $(IADTM_CONSOLE_DIR)/hvl/reference/gate_w_system.manifest
NES_GATE_U_WINDOW_ARG ?= +window_trace=$(NES_GATE_U_WINDOW_TRACE)
NES_PPM_TO_PNG := $(IADTM_CONSOLE_DIR)/sw/nes_tools/ppm_to_png.py
NES_SIM_TB := $(IADTM_CONSOLE_DIR)/hvl/nes_fpga_rom_tb.sv
NES_CPU_HDL_SRCS := $(shell find $(IADTM_IP_DIRECTORY)/units/cpu/mos_6502 -type f -path '*/hdl/*.sv' | sort)
# math_common_pkg first: the fixed_point sources import it (clog2)
NES_MATH_HDL_SRCS := $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv \
	$(shell find $(IADTM_IP_DIRECTORY)/units/math/fixed_point -type f -path '*/hdl/*.sv' | sort)
NES_CPU_SW_DIR := $(IADTM_IP_DIRECTORY)/units/cpu/mos_6502/sw

# Files nes_rom writes. nes_cart_data.svh, nes_chr_rom_data.svh,
# nes_chr_rom_init.svh, nes_chr_rom_planes.svh and nes_prg_data.hex are tracked
# (bounce_ball.nes).
NES_GENERATED_FILES := $(NES_ROM_OUT) \
	$(IADTM_CONSOLE_DIR)/hdl/nes_prg_data.hex \
	$(IADTM_CONSOLE_DIR)/hdl/nes_prg_ram_data.hex \
	$(IADTM_CONSOLE_DIR)/hdl/nes_chr_rom_data.svh \
	$(IADTM_CONSOLE_DIR)/hdl/nes_chr_rom_init.svh \
	$(IADTM_CONSOLE_DIR)/hdl/nes_chr_rom_planes.svh \
	$(NES_ROM_MANIFEST)

# NES_PRESERVE_GENERATED: shell prologue for check targets that embed their
# own ROM. It copies NES_GENERATED_FILES aside and restores them byte for byte
# when the recipe's shell exits, pass or fail. Regenerating from
# bounce_ball.nes instead would write this checkout's absolute path into the
# tracked nes_cart_data.svh. Each use gets its own backup directory, so nested
# uses (nes_gate_w_check -> nes_mapper4_integrated_check) do not collide. The
# restore copies without -p so the files get a new mtime, which makes later
# incremental builds rebuild against the restored ROM.
define NES_PRESERVE_GENERATED
	mkdir -p "$(IADTM_CONSOLE_DIR)/sw/out"; \
	nes_backup_dir=$$(mktemp -d "$(IADTM_CONSOLE_DIR)/sw/out/.generated_backup.XXXXXX"); \
	for generated_file in $(NES_GENERATED_FILES); do \
		if [[ -f "$$generated_file" ]]; then cp "$$generated_file" "$$nes_backup_dir/"; fi; \
	done; \
	nes_restore_generated() { \
		restore_status=0; \
		for generated_file in $(NES_GENERATED_FILES); do \
			backup_file="$$nes_backup_dir/$$(basename "$$generated_file")"; \
			if [[ -f "$$backup_file" ]]; then cp "$$backup_file" "$$generated_file" || restore_status=1; \
			else rm -f "$$generated_file" || restore_status=1; fi; \
		done; \
		rm -rf -- "$${nes_backup_dir:?}" || restore_status=1; \
		return $$restore_status; \
	}; \
	trap 'command_status=$$?; nes_restore_generated || command_status=1; exit $$command_status' EXIT
endef

.PHONY: all build clean help \
	nes_build nes_from_src nes_hello nes_color nes_color_video nes_bounce nes_bounce_video nes_level_a nes_level_a_plus nes_level_b nes_level_c nes_level_c_plus nes_level_d nes_level_d_plus nes_level_e nes_level_f nes_level_g nes_level_h nes_level_i nes_level_j nes_level_k nes_level_l nes_level_m nes_level_n nes_level_o nes_level_p nes_level_p_plus nes_level_q nes_gate_s_check nes_gate_t_check nes_gate_u_check nes_gate_v_check nes_gate_w_check nes_gate_w_state_check nes_gate_w_system_check nes_gate_w_record nes_sim_all nes_public_rom_check nes_public_rom_questa nes_gate_u_window_check nes_compat_check nes_trace_parity_check nes_joypad_check nes_oam_check nes_oam_dma_check nes_dmc_dma_check nes_interrupt_check nes_ppu_regs_check nes_ppu_timing_check nes_four_screen_check nes_cart_persistence_check nes_rom nes_sim nes_sim_smoke nes_sim_video nes_sprite_check nes_audio_check nes_cart_check nes_mapper1_check nes_mapper2_check nes_mapper3_check nes_mapper7_check nes_mapper9_check nes_mapper9_integrated_check nes_mapper4_integrated_check

nes_dislplay: fpga_display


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
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_joypad_map_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_joypad_map_tb.sv
	./obj_dir/Vnes_joypad_map_tb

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

nes_gate_s_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_gate_s_regs --top-module nes_ppu_regs_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_ppu_regs_tb.sv
	./obj_dir_nes_gate_s_regs/Vnes_ppu_regs_tb
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_gate_s_eval --top-module nes_2c02_sprite_eval_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_sprite_eval.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_2c02_sprite_eval_tb.sv
	./obj_dir_nes_gate_s_eval/Vnes_2c02_sprite_eval_tb
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_gate_s_pixels --top-module nes_2c02_background_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_sprite_eval.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_background.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_2c02_background_tb.sv
	./obj_dir_nes_gate_s_pixels/Vnes_2c02_background_tb
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_gate_s_frame --top-module nes_2c02_reference_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_timing.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_sprite_eval.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_background.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_framebuffer.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_reference.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_2c02_reference_tb.sv
	./obj_dir_nes_gate_s_frame/Vnes_2c02_reference_tb

nes_gate_t_check:
	$(MAKE) -C $(NES_CPU_SW_DIR) baseline_unit_tests
	$(MAKE) -C $(NES_CPU_SW_DIR) integration_test
	$(MAKE) -C $(NES_CPU_SW_DIR) twoa03_decimal_test
	$(MAKE) -C $(NES_CPU_SW_DIR) bus_cycle_test
	$(MAKE) -C $(NES_CPU_SW_DIR) timing_test
	$(MAKE) -C $(NES_CPU_SW_DIR) regression
	$(MAKE) nes_oam_dma_check
	$(MAKE) nes_dmc_dma_check
	$(MAKE) nes_interrupt_check

# nes_gate_u_window_check: the Gate U APU bench alone (frame-sequencer edges,
# channel units, DMC, mixer, and the fixed 256-cycle pulse-window hash).
# nes_gate_w_check uses it as its audio-window part.
nes_gate_u_window_check:
	@rm -rf obj_dir_nes_gate_u
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_gate_u --top-module nes_apu_gate_u_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_apu_gate_u_tb.sv
	./obj_dir_nes_gate_u/Vnes_apu_gate_u_tb $(NES_GATE_U_WINDOW_ARG)

nes_gate_u_check:
	$(MAKE) nes_gate_u_window_check
	$(MAKE) nes_audio_check
	$(MAKE) nes_dmc_dma_check
	$(MAKE) nes_interrupt_check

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
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_interrupt_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_interrupt_tb.sv
	./obj_dir/Vnes_interrupt_tb

nes_level_o:
	$(MAKE) nes_level_n
	$(MAKE) nes_compat_check

# The demo ROMs are built here rather than through nes_hello/nes_color/
# nes_bounce prerequisites: those embed their ROM, and they would run before
# NES_PRESERVE_GENERATED takes its copy.
nes_compat_check:
	@set -e; \
	$(NES_PRESERVE_GENERATED); \
	cl65 -t nes -O -o "$(NES_HELLO_ROM)" "$(NES_HELLO_SRC)"; \
	cl65 -t nes -O -o "$(NES_COLOR_ROM)" "$(NES_COLOR_SRC)"; \
	cl65 -t nes -O -o "$(NES_BOUNCE_ROM)" "$(NES_BOUNCE_SRC)"; \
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

# NES_PARITY_CYCLES board cycles are about 214,000 CPU cycles at the 2A03
# rate (one CPU cycle per three PPU dots); the smoke ROM makes about 47,700
# fetches in them. The minimums were 500,000 fetches and 100,000 writes when
# the CPU ran one cycle per system clock (BUG-063), and are scaled by the
# same 13.97.
nes_trace_parity_check:
	@mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	cl65 -t nes -O -o "$(NES_SMOKE_ROM)" "$(NES_SMOKE_SRC)"
	@set -e; \
	$(NES_PRESERVE_GENERATED); \
	$(MAKE) nes_sim NES_ROM="$(abspath $(NES_SMOKE_ROM))" \
		NES_SIM_ARGS="+sim_cycles=$(NES_PARITY_CYCLES) +min_unique_fetches=6 +require_pc_progress=1 +require_ram_write_check=1 +expected_write_addr=0002 +expected_write_data=5A +min_fetches=35000 +min_bus_writes=7000 +reference_trace=$(abspath $(NES_PARITY_TRACE)) +reference_trace_entries=64"

# Gate W shared sources: nes_gate_w_record/nes_gate_w_check build the
# fpga_rom_tb standalone (dedicated --Mdir) instead of routing through the
# shared `nes_sim`/obj_dir target, so a stale shared obj_dir binary can never
# be silently reused (verilator/make incremental rebuild in the shared
# obj_dir has been observed to skip rebuilding after .sv edits and rerun a
# stale binary that ignores the new plusargs entirely).
define NES_GATE_W_BUILD
	rm -rf obj_dir_nes_gate_w; \
	CCACHE_DISABLE=1 $(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal \
		--top-module nes_fpga_rom_tb --Mdir obj_dir_nes_gate_w \
		-I$(IADTM_CONSOLE_DIR)/hdl --binary -o Vnes_gate_w \
		"$(NES_SIM_TB)" \
		$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
		$(NES_CPU_HDL_SRCS) $(NES_MATH_HDL_SRCS)
endef

# Sources for a full-cartridge nes top (every mapper), used by the Gate W
# system fixture.
NES_FULL_CART_SIM_SRCS := "$(NES_SIM_TB)" \
	$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_mapper3.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_mapper4.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
	$(NES_CPU_HDL_SRCS) $(NES_MATH_HDL_SRCS)

# nes_gate_w_system_check: the Gate W system fixture (gate_w_system.s, MMC3)
# keeps CPU, PPU, OAM DMA, joypad, APU and mapper busy together, and compares
# its event trace (first divergent CPU cycle), frame CRC32 and NMI/IRQ edge
# counts against hvl/reference. NES_GATE_W_SYSTEM_RECORD=1 writes them instead.
# Verilator regenerates the model on every run, so its own --Mdir is enough.
# A frame is 29,781 CPU cycles, about 832,000 board cycles (the PPU dot
# rate is 5.37 MHz of the 25 MHz system clock, the CPU one third of it).
# 14M board cycles (about 16.8 frames, 501,000 CPU cycles) cover the ROM's
# two vblank waits, its two counted frames and a dozen more frames of NMIs
# and IRQs. VGA frames are 420,000 system clocks; frame 8 is captured, well
# after the ROM turns rendering on (about 87,000 CPU cycles in).
NES_GATE_W_SYSTEM_CYCLES ?= 14000000
NES_GATE_W_SYSTEM_RECORD ?= 0
# NES_GATE_W_SYSTEM_ARGS: extra plusargs, e.g. +debug_bus_from=N +debug_bus_to=M
NES_GATE_W_SYSTEM_ARGS ?=
nes_gate_w_system_check:
	@set -e; \
	$(NES_PRESERVE_GENERATED); \
	cl65 -C "$(NES_MMC3_GATE_R_CFG)" -o "$(NES_GATE_W_SYSTEM_ROM)" "$(NES_GATE_W_SYSTEM_SRC)"; \
	$(MAKE) nes_rom NES_ROM="$(abspath $(NES_GATE_W_SYSTEM_ROM))"; \
	CCACHE_DISABLE=1 $(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal \
		--top-module nes_fpga_rom_tb --Mdir obj_dir_nes_gate_w_system \
		-I$(IADTM_CONSOLE_DIR)/hdl --binary -o Vnes_gate_w_system \
		$(NES_FULL_CART_SIM_SRCS); \
	reset_vector=$$(sed -n 's/^reset_vector=0x//p' "$(NES_ROM_MANIFEST)" | head -n1); \
	common="+expected_reset_vector=$$reset_vector +sim_cycles=$(NES_GATE_W_SYSTEM_CYCLES) +min_unique_fetches=6 +require_pc_progress=1 +require_ram_write_check=1 +expected_write_addr=001F +expected_write_data=57 +capture_frame=8 +bmp_file=$(NES_SIM_PPM) $(NES_GATE_W_SYSTEM_ARGS)"; \
	log="$(IADTM_CONSOLE_DIR)/sw/out/gate_w_system.log"; \
	if [[ "$(NES_GATE_W_SYSTEM_RECORD)" == 1 ]]; then \
		./obj_dir_nes_gate_w_system/Vnes_gate_w_system $$common \
			+record_event_trace=$(NES_GATE_W_SYSTEM_TRACE) 2>&1 | tee "$$log"; \
		[[ $${PIPESTATUS[0]} == 0 ]]; \
		frame_crc32=$$(sed -n 's/^GATE_W: frame_crc32=\([0-9a-f]*\).*/\1/p' "$$log" | head -n1); \
		nmi_edges=$$(sed -n 's/^GATE_W: frame_crc32=.* nmi_edges=\([0-9]*\).*/\1/p' "$$log" | head -n1); \
		irq_edges=$$(sed -n 's/^GATE_W: frame_crc32=.* irq_edges=\([0-9]*\).*/\1/p' "$$log" | head -n1); \
		printf 'source=gate_w_system.s\nsim_cycles=%s\nframe_crc32=%s\nnmi_edges=%s\nirq_edges=%s\n' \
			"$(NES_GATE_W_SYSTEM_CYCLES)" "$$frame_crc32" "$$nmi_edges" "$$irq_edges" > $(NES_GATE_W_SYSTEM_MANIFEST); \
		echo "INFO: wrote $(NES_GATE_W_SYSTEM_TRACE) and $(NES_GATE_W_SYSTEM_MANIFEST)"; \
	else \
		frame_crc32=$$(sed -n 's/^frame_crc32=//p' "$(NES_GATE_W_SYSTEM_MANIFEST)"); \
		nmi_edges=$$(sed -n 's/^nmi_edges=//p' "$(NES_GATE_W_SYSTEM_MANIFEST)"); \
		irq_edges=$$(sed -n 's/^irq_edges=//p' "$(NES_GATE_W_SYSTEM_MANIFEST)"); \
		./obj_dir_nes_gate_w_system/Vnes_gate_w_system $$common \
			+event_trace=$(NES_GATE_W_SYSTEM_TRACE) \
			+expected_frame_crc32=$$frame_crc32 +expected_nmi_edges=$$nmi_edges +expected_irq_edges=$$irq_edges; \
	fi

# nes_public_rom_check: Gate X, one public test ROM. The ROM's generated
# headers and PRG image go to NES_PUBLIC_DIR (absolute paths, that directory
# ahead of hdl/ on the include path), so runs of different ROMs do not touch
# the tracked headers or each other and can run in parallel. The bench judges
# the result by NES_PUBLIC_PROTOCOL (6000, f8, screen or nestest; see GATE_X
# in hvl/nes_fpga_rom_tb.sv) and gives up after NES_PUBLIC_FRAMES frames of
# about 832,000 board cycles. NES_PUBLIC_CART_ARGS goes to nes_ines_to_cart.py
# (gate_x_roms.tsv's cart column, e.g. --mmc3-revision A). run_gate_x.py drives
# it over the whole suite.
NES_PUBLIC_ROM ?=
NES_PUBLIC_PROTOCOL ?= 6000
NES_PUBLIC_FRAMES ?= 600
NES_PUBLIC_NAME ?= $(basename $(notdir $(NES_PUBLIC_ROM)))
NES_PUBLIC_DIR ?= $(IADTM_CONSOLE_DIR)/sw/out/public/$(NES_PUBLIC_NAME)
NES_PUBLIC_ARGS ?=
NES_PUBLIC_CART_ARGS ?=
# The ZedBoard's renderer configuration (the sign-off board): the CHR planes in
# synchronous RAM and the frame-buffer build, whose raster is locked to the 2C02
# so sprite 0 hit and overflow land on the 2C02's dots. Set it empty for the
# VGA-scan raster (the QMTECH build), whose sprite timing is approximate.
NES_PUBLIC_DEFINES ?= NES_FRAME_BUFFER NES_SYNC_CHR
NES_PUBLIC_SIM_SRCS := $(NES_FULL_CART_SIM_SRCS) $(IADTM_CONSOLE_DIR)/hdl/nes_mapper7.sv \
	$(IADTM_CONSOLE_DIR)/hdl/nes_mapper9.sv
nes_public_rom_check:
	@set -e; \
	if [[ ! -f "$(NES_PUBLIC_ROM)" ]]; then \
		echo "ERROR: NES_PUBLIC_ROM='$(NES_PUBLIC_ROM)' not found (python3 $(IADTM_CONSOLE_DIR)/sw/nes_tools/fetch_test_roms.py)"; \
		exit 2; \
	fi; \
	mkdir -p "$(NES_PUBLIC_DIR)"; \
	python3 $(NES_ROM_GEN) "$(abspath $(NES_PUBLIC_ROM))" --absolute-paths $(NES_PUBLIC_CART_ARGS) \
		--output "$(NES_PUBLIC_DIR)/nes_cart_data.svh" --manifest "$(NES_PUBLIC_DIR)/rom_manifest.txt"; \
	if ! CCACHE_DISABLE=1 $(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal \
		$(addprefix -D,$(NES_PUBLIC_DEFINES)) \
		--top-module nes_fpga_rom_tb --Mdir "$(NES_PUBLIC_DIR)/obj" \
		-I"$(NES_PUBLIC_DIR)" -I$(IADTM_CONSOLE_DIR)/hdl --binary -o Vpublic \
		$(NES_PUBLIC_SIM_SRCS) > "$(NES_PUBLIC_DIR)/build.log" 2>&1; then \
		tail -n 30 "$(NES_PUBLIC_DIR)/build.log"; \
		echo "FAIL: build of $(NES_PUBLIC_NAME)"; \
		exit 1; \
	fi; \
	reset_vector=$$(sed -n 's/^reset_vector=0x//p' "$(NES_PUBLIC_DIR)/rom_manifest.txt" | head -n1); \
	"$(NES_PUBLIC_DIR)/obj/Vpublic" +public_rom=$(NES_PUBLIC_PROTOCOL) \
		+sim_cycles=$$(( $(NES_PUBLIC_FRAMES) * 832000 )) +expected_reset_vector=$$reset_vector \
		+bmp_file=$(NES_PUBLIC_DIR)/frame.ppm $(NES_PUBLIC_ARGS)

# nes_public_rom_questa: nes_public_rom_check on Questa (QUESTA_HOME, tools.mk),
# with the same ROM variables; run_gate_x.py --sim questa drives it over the
# suite. vlog compiles the design in seconds, so there is no per-ROM C++ build.
# Questa is 4-state: memories start at 0 (NES_QUESTA_VOPTARGS, +initmem+0, as
# FPGA block RAM powers up and as Verilator models it) and registers start at
# X, so a missing reset or an undriven net shows instead of reading as 0.
# The Windows Questa binaries need Windows paths: the generated headers'
# absolute paths are rewritten, and path-valued NES_PUBLIC_ARGS must already
# be Windows paths (wslpath -m). The licence comes from Windows' own
# LM_LICENSE_FILE (WSL's, set for Quartus, is not passed through). Its log is
# vsim's with the "# " prefix and CRs stripped, so it reads like the Verilator
# run's; the target fails unless the bench prints PASS.
NES_PUBLIC_QUESTA_DIR ?= $(IADTM_CONSOLE_DIR)/sw/out/public_questa/$(NES_PUBLIC_NAME)
NES_QUESTA_VOPTARGS ?= +initmem+0
nes_public_rom_questa:
	@set -e; \
	if [[ "$(QUESTA_AVAILABLE)" == "0" ]]; then \
		echo "ERROR: QuestaSim not found; set QUESTA_HOME"; exit 2; \
	fi; \
	if [[ ! -f "$(NES_PUBLIC_ROM)" ]]; then \
		echo "ERROR: NES_PUBLIC_ROM='$(NES_PUBLIC_ROM)' not found (python3 $(IADTM_CONSOLE_DIR)/sw/nes_tools/fetch_test_roms.py)"; \
		exit 2; \
	fi; \
	rm -rf "$(NES_PUBLIC_QUESTA_DIR)"; mkdir -p "$(NES_PUBLIC_QUESTA_DIR)"; \
	python3 $(NES_ROM_GEN) "$(abspath $(NES_PUBLIC_ROM))" --absolute-paths $(NES_PUBLIC_CART_ARGS) \
		--output "$(NES_PUBLIC_QUESTA_DIR)/nes_cart_data.svh" --manifest "$(NES_PUBLIC_QUESTA_DIR)/rom_manifest.txt"; \
	win_dir=$$(wslpath -m "$(NES_PUBLIC_QUESTA_DIR)"); \
	sed -i "s|$(NES_PUBLIC_QUESTA_DIR)|$$win_dir|g" "$(NES_PUBLIC_QUESTA_DIR)"/*.svh; \
	"$(VLIB)" "$$win_dir/work" > /dev/null; \
	if ! "$(VLOG)" -sv -suppress 7061 -work "$$win_dir/work" $(addprefix +define+,$(NES_PUBLIC_DEFINES)) \
		+incdir+$$win_dir +incdir+$(call to_win,$(IADTM_CONSOLE_DIR)/hdl) \
		-y $(call to_win,$(IADTM_CONSOLE_DIR)/hdl) +libext+.sv \
		$(call to_win_list,$(subst ",,$(NES_PUBLIC_SIM_SRCS))) > "$(NES_PUBLIC_QUESTA_DIR)/vlog.log" 2>&1; then \
		grep -E '\*\* (Error|Fatal)' "$(NES_PUBLIC_QUESTA_DIR)/vlog.log" | head -n 20; \
		echo "FAIL: build of $(NES_PUBLIC_NAME)"; \
		exit 1; \
	fi; \
	reset_vector=$$(sed -n 's/^reset_vector=0x//p' "$(NES_PUBLIC_QUESTA_DIR)/rom_manifest.txt" | head -n1); \
	"$(VSIM)" -c -lib "$$win_dir/work" $(if $(strip $(NES_QUESTA_VOPTARGS)),-voptargs="$(NES_QUESTA_VOPTARGS)") \
		nes_fpga_rom_tb +public_rom=$(NES_PUBLIC_PROTOCOL) \
		+sim_cycles=$$(( $(NES_PUBLIC_FRAMES) * 832000 )) +expected_reset_vector=$$reset_vector \
		+bmp_file=$$win_dir/frame.ppm $(NES_PUBLIC_ARGS) \
		-do "onerror {quit -f}; run -all; quit -f" < /dev/null 2>&1 \
		| tr -d '\r' | sed 's/^# //' | tee "$(NES_PUBLIC_QUESTA_DIR)/vsim.log"; \
	grep -q '^PASS: public ROM' "$(NES_PUBLIC_QUESTA_DIR)/vsim.log"

# nes_gate_w_record: (re)generate the Gate W golden state trace + manifest
# (frame CRC32, NMI/IRQ edge counts) from the deterministic smoke ROM. Run
# this only when a deliberate, reviewed RTL/timing change moves the golden
# reference; nes_gate_w_check must otherwise stay green against committed
# reference artifacts.
nes_gate_w_record:
	@mkdir -p $(IADTM_CONSOLE_DIR)/sw/out $(dir $(NES_GATE_W_STATE_TRACE))
	cl65 -t nes -O -o "$(NES_SMOKE_ROM)" "$(NES_SMOKE_SRC)"
	@set -e; \
	$(NES_PRESERVE_GENERATED); \
	$(MAKE) nes_rom NES_ROM="$(abspath $(NES_SMOKE_ROM))"; \
	$(NES_GATE_W_BUILD); \
	NES_RESET_VEC=$$(sed -n 's/^reset_vector=0x//p' "$(NES_ROM_MANIFEST)" | head -n1); \
	./obj_dir_nes_gate_w/Vnes_gate_w \
		+expected_reset_vector=$$NES_RESET_VEC \
		+sim_cycles=$(NES_PARITY_CYCLES) +min_unique_fetches=6 +require_pc_progress=1 +require_ram_write_check=1 +expected_write_addr=0002 +expected_write_data=5A \
		+record_golden_state_trace=$(abspath $(NES_GATE_W_STATE_TRACE)) \
		+record_event_trace=$(NES_GATE_W_EVENT_TRACE) \
		+bmp_file=$(NES_SIM_PPM) \
		2>&1 | tee $(IADTM_CONSOLE_DIR)/sw/out/gate_w_record.log; \
	frame_crc32=$$(sed -n 's/^GATE_W: frame_crc32=\([0-9a-f]*\).*/\1/p' $(IADTM_CONSOLE_DIR)/sw/out/gate_w_record.log | head -n1); \
	nmi_edges=$$(sed -n 's/.*nmi_edges=\([0-9]*\).*/\1/p' $(IADTM_CONSOLE_DIR)/sw/out/gate_w_record.log | head -n1); \
	irq_edges=$$(sed -n 's/.*irq_edges=\([0-9]*\).*/\1/p' $(IADTM_CONSOLE_DIR)/sw/out/gate_w_record.log | head -n1); \
	printf 'source=smoke_progress.s\nsim_cycles=%s\nentries=%s\nframe_crc32=%s\nnmi_edges=%s\nirq_edges=%s\n' \
		"$(NES_PARITY_CYCLES)" "$(NES_GATE_W_ENTRIES)" "$$frame_crc32" "$$nmi_edges" "$$irq_edges" > $(NES_GATE_W_MANIFEST); \
	echo "INFO: wrote $(NES_GATE_W_STATE_TRACE), $(NES_GATE_W_EVENT_TRACE) and $(NES_GATE_W_MANIFEST)"
	$(MAKE) nes_mapper4_integrated_check NES_MMC3_EVENT_ARG=+record_event_trace=$(NES_MMC3_EVENT_TRACE)
	$(MAKE) nes_gate_u_window_check NES_GATE_U_WINDOW_ARG=+record_window_trace=$(NES_GATE_U_WINDOW_TRACE)
	$(MAKE) nes_gate_w_system_check NES_GATE_W_SYSTEM_RECORD=1
	@echo "INFO: wrote $(NES_MMC3_EVENT_TRACE), $(NES_GATE_U_WINDOW_TRACE) and $(NES_GATE_W_SYSTEM_TRACE)"

# nes_sim_all: every NES simulation check on this board Makefile, in the
# order iadtm_ip/tools/regression_targets.txt lists them (Levels A-Q, Gates
# R-W, mappers, DMA, audio, cartridge). Each runs even if an earlier one
# fails; its output goes to NES_SIM_ALL_LOG_DIR/<target>.log and the summary
# names every failing target. Needs only Verilator 5, cc65 and Python 3 on
# PATH (CI: .github/workflows/nes_ci_gate.yml); the ROM-embedding targets
# restore the tracked generated headers, so the tree is clean afterwards.
NES_SIM_ALL_TARGETS := nes_ppu_regs_check nes_joypad_check nes_oam_check \
	nes_sprite_check nes_ppu_timing_check nes_gate_s_check nes_gate_t_check \
	nes_gate_u_check nes_gate_v_check nes_gate_w_check nes_interrupt_check \
	nes_compat_check nes_trace_parity_check nes_mapper1_check nes_mapper2_check \
	nes_mapper3_check nes_mapper4_integrated_check nes_mapper7_check \
	nes_mapper9_check nes_mapper9_integrated_check \
	nes_four_screen_check nes_oam_dma_check nes_dmc_dma_check nes_audio_check \
	nes_cart_check nes_cart_persistence_check
NES_SIM_ALL_LOG_DIR ?= $(IADTM_CONSOLE_DIR)/sw/out/sim_all
nes_sim_all:
	@mkdir -p "$(NES_SIM_ALL_LOG_DIR)"; \
	failed=""; passed=0; \
	for target in $(NES_SIM_ALL_TARGETS); do \
		log="$(NES_SIM_ALL_LOG_DIR)/$$target.log"; \
		start=$$(date +%s); \
		if $(MAKE) --no-print-directory $$target > "$$log" 2>&1; then \
			passed=$$((passed + 1)); verdict=PASS; \
		else \
			failed="$$failed $$target"; verdict=FAIL; \
		fi; \
		printf '%-4s %4ss  %s\n' "$$verdict" "$$(( $$(date +%s) - start ))" "$$target"; \
		if [[ "$$verdict" == FAIL ]]; then tail -n 20 "$$log" | sed 's/^/    /'; fi; \
	done; \
	echo "NES_SIM_ALL: $$passed passed; logs in $(NES_SIM_ALL_LOG_DIR)"; \
	if [[ -n "$$failed" ]]; then echo "FAIL: NES simulation checks:$$failed"; exit 1; fi; \
	echo "PASS: all $$passed NES simulation checks"

# nes_gate_w_check: Gate W (System Golden Parity), one command for all three
# golden comparisons. Each part runs even if an earlier one fails; the summary
# names each failing subsystem, and its log above carries the first divergence.
#   cpu/ppu/irq  nes_gate_w_state_check: smoke ROM golden-state trace, frame
#                CRC32, NMI/IRQ edge counts
#   mapper       nes_mapper4_integrated_check: Gate R MMC3 ROM through the full
#                nes top (PRG/CHR windows, mirroring, A12 IRQ, vector entry),
#                plus its event trace
#   audio        nes_gate_u_window_check: Gate U APU bench and the 256-cycle
#                pulse window, compared sample by sample
#   system       nes_gate_w_system_check: gate_w_system.s runs CPU, PPU, OAM
#                DMA, joypad, APU and MMC3 together; event trace, frame CRC32
#                and NMI/IRQ edge counts
# The mapper and system parts compare a CPU-cycle-stamped event trace, so each
# part's mismatch names the first divergent cycle.
nes_gate_w_check:
	@failed=""; \
	echo "GATE_W: [cpu/ppu/irq] nes_gate_w_state_check"; \
	$(MAKE) nes_gate_w_state_check || failed="$$failed cpu/ppu/irq(nes_gate_w_state_check)"; \
	echo "GATE_W: [mapper] nes_mapper4_integrated_check"; \
	$(MAKE) nes_mapper4_integrated_check || failed="$$failed mapper(nes_mapper4_integrated_check)"; \
	echo "GATE_W: [audio] nes_gate_u_window_check"; \
	$(MAKE) nes_gate_u_window_check || failed="$$failed audio(nes_gate_u_window_check)"; \
	echo "GATE_W: [system] nes_gate_w_system_check"; \
	$(MAKE) nes_gate_w_system_check || failed="$$failed system(nes_gate_w_system_check)"; \
	if [[ -n "$$failed" ]]; then \
		echo "FAIL: NES Gate W golden parity; divergent subsystem(s):$$failed"; \
		exit 1; \
	fi; \
	echo "PASS: NES Gate W golden parity (cpu/ppu/irq state trace, mapper, audio window, system event trace)"

# nes_gate_w_state_check: replays the smoke ROM and compares the per-fetch
# PC/opcode/PPU-dot/PPU-scanline/NMI-edge/IRQ-edge golden-state trace plus the
# whole-frame CRC32 and total NMI/IRQ edge counts against the committed
# reference artifacts. A mismatch fails on the first divergent trace entry,
# identifying the divergent cycle.
nes_gate_w_state_check:
	@mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	cl65 -t nes -O -o "$(NES_SMOKE_ROM)" "$(NES_SMOKE_SRC)"
	@set -e; \
	$(NES_PRESERVE_GENERATED); \
	$(MAKE) nes_rom NES_ROM="$(abspath $(NES_SMOKE_ROM))"; \
	$(NES_GATE_W_BUILD); \
	NES_RESET_VEC=$$(sed -n 's/^reset_vector=0x//p' "$(NES_ROM_MANIFEST)" | head -n1); \
	sim_cycles=$$(sed -n 's/^sim_cycles=//p' "$(NES_GATE_W_MANIFEST)" | head -n1); \
	entries=$$(sed -n 's/^entries=//p' "$(NES_GATE_W_MANIFEST)" | head -n1); \
	frame_crc32=$$(sed -n 's/^frame_crc32=//p' "$(NES_GATE_W_MANIFEST)" | head -n1); \
	nmi_edges=$$(sed -n 's/^nmi_edges=//p' "$(NES_GATE_W_MANIFEST)" | head -n1); \
	irq_edges=$$(sed -n 's/^irq_edges=//p' "$(NES_GATE_W_MANIFEST)" | head -n1); \
	./obj_dir_nes_gate_w/Vnes_gate_w \
		+expected_reset_vector=$$NES_RESET_VEC \
		+sim_cycles=$$sim_cycles +min_unique_fetches=6 +require_pc_progress=1 +require_ram_write_check=1 +expected_write_addr=0002 +expected_write_data=5A \
		+golden_state_trace=$(abspath $(NES_GATE_W_STATE_TRACE)) +golden_state_trace_entries=$$entries \
		+event_trace=$(NES_GATE_W_EVENT_TRACE) \
		+expected_frame_crc32=$$frame_crc32 +expected_nmi_edges=$$nmi_edges +expected_irq_edges=$$irq_edges \
		+bmp_file=$(NES_SIM_PPM)

nes_mapper4_integrated_check:
	@set -e; \
	$(NES_PRESERVE_GENERATED); \
	echo "[MMC3] Building deterministic Gate R ROM fixture"; \
	cl65 -C "$(NES_MMC3_GATE_R_CFG)" -o "$(NES_MMC3_GATE_R_ROM)" "$(NES_MMC3_GATE_R_SRC)"; \
	$(MAKE) nes_rom NES_ROM="$(abspath $(NES_MMC3_GATE_R_ROM))"; \
	rm -rf obj_dir_nes_mapper4_integrated; \
	CCACHE_DISABLE=1 $(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal \
		--top-module nes_fpga_rom_tb --Mdir obj_dir_nes_mapper4_integrated \
		-I$(IADTM_CONSOLE_DIR)/hdl --binary -o Vnes_mapper4_integrated_tb \
		"$(NES_SIM_TB)" \
		$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper3.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper4.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
		$(NES_CPU_HDL_SRCS) $(NES_MATH_HDL_SRCS); \
	reset_vector=$$(sed -n 's/^reset_vector=0x//p' "$(NES_ROM_MANIFEST)" | head -n1); \
	irq_vector=$$(sed -n 's/^irq_vector=0x//p' "$(NES_ROM_MANIFEST)" | head -n1); \
	./obj_dir_nes_mapper4_integrated/Vnes_mapper4_integrated_tb \
		+expected_reset_vector=$$reset_vector +expected_irq_vector=$$irq_vector \
		+sim_cycles=$(NES_COMPAT_CYCLES) +min_unique_fetches=6 +require_pc_progress=1 \
		+require_mapper4_integration=1 $(NES_MMC3_EVENT_ARG) +bmp_file=$(NES_SIM_PPM)

nes_oam_dma_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_oam_dma_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper3.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper4.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_oam_dma_tb.sv
	./obj_dir/Vnes_oam_dma_tb

nes_dmc_dma_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_dmc_dma_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_dmc_dma_tb.sv
	./obj_dir/Vnes_dmc_dma_tb

nes_audio_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_apu_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_apu.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_oam_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_dmc_dma.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_apu_tb.sv
	./obj_dir/Vnes_apu_tb

nes_level_p_plus:
	$(MAKE) nes_level_e
	$(MAKE) nes_bounce

# nes_cart_check: directed nes_cart/nes_mapper0 PRG mirroring checks. Depends on
# nes_rom having populated hdl/nes_cart_data.svh + nes_prg_data.hex already
# (nes_level_q pulls this in via nes_level_p_plus).
nes_cart_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_cart_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_cart_tb.sv
	./obj_dir/Vnes_cart_tb

nes_mapper1_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_mapper1_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_mapper1_tb.sv
	./obj_dir/Vnes_mapper1_tb

nes_mapper2_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_mapper2_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_mapper2_tb.sv
	./obj_dir/Vnes_mapper2_tb

nes_mapper3_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_mapper3 --top-module nes_mapper3_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper3.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_mapper3_tb.sv
	./obj_dir_nes_mapper3/Vnes_mapper3_tb

nes_mapper7_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_mapper7 --top-module nes_mapper7_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper7.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_mapper7_tb.sv
	./obj_dir_nes_mapper7/Vnes_mapper7_tb

nes_mapper9_check:
	$(MAKE) -C $(IADTM_CONSOLE_DIR) nes_mapper9_check VERILATOR=$(VERILATOR_DIRECT)

# nes_mapper9_integrated_check: the MMC2 through the whole nes top, in the ZedBoard's
# renderer configuration. mmc2_latch.s checks the PRG banks itself and then shows a still
# picture whose tiles depend on the CHR latches; the picture's CRC32 is compared with the one
# in NES_MMC2_MANIFEST, which was recorded from a frame that matched MAME's pixel for pixel
# (sw/nes_tools/compare_mame_frame.py). The ROM's own files go to sw/out/mmc2_latch, so this
# does not touch the tracked headers.
NES_MMC2_DIR := $(IADTM_CONSOLE_DIR)/sw/out/mmc2_latch
nes_mapper9_integrated_check:
	@mkdir -p "$(NES_MMC2_DIR)"
	cl65 -C "$(NES_MMC2_CFG)" -o "$(NES_MMC2_ROM)" "$(NES_MMC2_SRC)"
	@set -e; \
	python3 $(NES_ROM_GEN) "$(NES_MMC2_ROM)" --absolute-paths \
		--output "$(NES_MMC2_DIR)/nes_cart_data.svh" --manifest "$(NES_MMC2_DIR)/rom_manifest.txt"; \
	CCACHE_DISABLE=1 $(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal $(addprefix -D,$(NES_PUBLIC_DEFINES)) \
		--top-module nes_fpga_rom_tb --Mdir "$(NES_MMC2_DIR)/obj" \
		-I"$(NES_MMC2_DIR)" -I$(IADTM_CONSOLE_DIR)/hdl --binary -o Vmmc2 $(NES_PUBLIC_SIM_SRCS); \
	reset_vector=$$(sed -n 's/^reset_vector=0x//p' "$(NES_MMC2_DIR)/rom_manifest.txt" | head -n1); \
	fb_crc32=$$(sed -n 's/^fb_crc32=//p' "$(NES_MMC2_MANIFEST)" | head -n1); \
	"$(NES_MMC2_DIR)/obj/Vmmc2" +expected_reset_vector=$$reset_vector \
		+sim_cycles=8000000 +min_unique_fetches=6 +require_pc_progress=1 +require_ram_write_check=1 \
		+expected_write_addr=001F +expected_write_data=59 \
		+expected_fb_crc32=$$fb_crc32 +fb_file=$(NES_MMC2_DIR)/frame.pgm +bmp_file=$(NES_MMC2_DIR)/frame.ppm

nes_four_screen_check:
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_four_screen --top-module nes_four_screen_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_sprite_eval.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_2c02_background.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
		$(IADTM_CONSOLE_DIR)/hvl/nes_four_screen_tb.sv
	./obj_dir_nes_four_screen/Vnes_four_screen_tb

nes_cart_persistence_check:
	@rm -f gate_v_save.hex gate_v_save.sav gate_v_roundtrip.hex gate_v_roundtrip.sav
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --Mdir obj_dir_nes_save_write --top-module nes_cart_persistence_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv $(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv $(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv $(IADTM_CONSOLE_DIR)/hdl/nes_mapper3.sv $(IADTM_CONSOLE_DIR)/hdl/nes_mapper4.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper7.sv $(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv $(IADTM_CONSOLE_DIR)/hvl/nes_cart_persistence_tb.sv
	./obj_dir_nes_save_write/Vnes_cart_persistence_tb
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal -DGATE_V_READBACK --Mdir obj_dir_nes_save_read --top-module nes_cart_persistence_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv $(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv $(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv $(IADTM_CONSOLE_DIR)/hdl/nes_mapper3.sv $(IADTM_CONSOLE_DIR)/hdl/nes_mapper4.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper7.sv $(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv $(IADTM_CONSOLE_DIR)/hvl/nes_cart_persistence_tb.sv
	./obj_dir_nes_save_read/Vnes_cart_persistence_tb
	python3 $(NES_SAVE_TOOL) decode gate_v_save.hex gate_v_save.sav
	python3 $(NES_SAVE_TOOL) encode gate_v_save.sav gate_v_roundtrip.hex
	python3 $(NES_SAVE_TOOL) decode gate_v_roundtrip.hex gate_v_roundtrip.sav
	cmp gate_v_save.sav gate_v_roundtrip.sav
	@rm -f gate_v_save.hex gate_v_save.sav gate_v_roundtrip.hex gate_v_roundtrip.sav

nes_gate_v_check:
	python3 $(IADTM_CONSOLE_DIR)/sw/nes_tools/test_nes_gate_v.py
	$(MAKE) nes_four_screen_check
	$(MAKE) nes_cart_persistence_check
	$(MAKE) nes_cart_check
	$(MAKE) nes_mapper1_check
	$(MAKE) nes_mapper2_check
	$(MAKE) nes_mapper3_check
	$(MAKE) nes_mapper7_check
	$(MAKE) nes_mapper9_check
	$(MAKE) -C $(IADTM_CONSOLE_DIR) nes_mapper4_check VERILATOR=$(VERILATOR_DIRECT)
	$(MAKE) nes_mapper4_integrated_check

nes_level_q:
	$(MAKE) nes_level_p_plus
	$(MAKE) nes_cart_check
	$(MAKE) nes_mapper1_check
	$(MAKE) nes_mapper2_check

nes_rom:
	@if [[ -z "$(NES_ROM)" ]]; then \
		echo "ERROR: set NES_ROM=/path/to/rom.nes"; \
		exit 2; \
	fi
	python3 $(NES_ROM_GEN) "$(NES_ROM)" \
		--output "$(NES_ROM_OUT)" \
		--manifest "$(NES_ROM_MANIFEST)" \
		$(if $(NES_SAVE_FILE),--save-file "$(abspath $(NES_SAVE_FILE))",)

nes_sim:
	@if [[ -n "$(NES_ROM)" ]]; then \
		$(MAKE) nes_rom NES_ROM="$(NES_ROM)"; \
	else \
		$(MAKE) nes_hello; \
	fi
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_fpga_rom_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		"$(NES_SIM_TB)" \
		$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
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
	@mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	cl65 -t nes -O -o "$(NES_SMOKE_ROM)" "$(NES_SMOKE_SRC)"
	$(MAKE) nes_rom NES_ROM="$(abspath $(NES_SMOKE_ROM))"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_fpga_rom_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		"$(NES_SIM_TB)" \
		$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper1.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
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
	@mkdir -p "$(dir $(NES_SIM_PPM))"
	$(VERILATOR_DIRECT) -sv $(VERILATOR_TIMING) -Wno-fatal --top-module nes_fpga_rom_tb -I$(IADTM_CONSOLE_DIR)/hdl --binary \
		"$(NES_SIM_TB)" \
		$(IADTM_CONSOLE_DIR)/hdl/nes.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cart.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper0.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_mapper2.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_prg_banks.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_ppu_regs.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_joypad.sv \
		$(IADTM_CONSOLE_DIR)/hdl/nes_vga_bg_test.sv \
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
	rm -f  *.log *.timestamp
	rm -rf obj_dir obj_dir_*
	rm -f  $(NES_SIM_PPM) $(NES_SIM_PNG)
	rm -f  V*_tb V*_tb.exe
help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make nes_build NES_SRC=/path/to/src.[c|s] [NES_SRC_OUT=$(IADTM_CONSOLE_DIR)/sw/out/compiled.nes] - build NES ROM with cc65' \
	  '  make nes_from_src NES_SRC=/path/to/src.[c|s] - build NES ROM then generate $(IADTM_CONSOLE_DIR)/hdl/nes_cart_data.svh' \
	  '  make nes_hello        - build $(IADTM_CONSOLE_DIR)/sw/nes_examples/hello_nes.c and generate $(IADTM_CONSOLE_DIR)/hdl/nes_cart_data.svh' \
	  '  make nes_bounce       - build $(IADTM_CONSOLE_DIR)/sw/nes_examples/bounce_ball.s and generate $(IADTM_CONSOLE_DIR)/hdl/nes_cart_data.svh' \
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
	  '  make nes_gate_s_check  - run native 2C02 hardware-quirk boundary and frame checks' \
	  '  make nes_level_j      - run Level I plus directed PPU timing checks' \
	  '  make nes_level_k      - run Level J plus pattern-backed sprite parity checks' \
	  '  make nes_level_l      - run Level K plus frame-sequenced APU behavior checks' \
	  '  make nes_level_m      - run Level L plus OAM and DMC DMA checks' \
	  '  make nes_level_n      - run Level M plus CPU/PPU/APU interrupt checks' \
	  '  make nes_interrupt_check - run directed frame IRQ, DMC IRQ, and PPU NMI checks' \
	  '  make nes_level_o      - run Level N plus the NROM compatibility ROM suite' \
	  '  make nes_compat_check - test local and optional external NROMs for boot progress and VGA activity' \
	  '  make nes_level_p      - run Level O plus golden fetch-trace and long-run parity checks' \
	  '  make nes_trace_parity_check - compare smoke ROM fetches to the golden trace during a long run' \
	  '  make nes_sim_all - every NES simulation check (Levels A-Q, Gates R-W, mappers, DMA, audio, cartridge) with a summary' \
	  '  make nes_gate_w_check - Gate W: golden-state trace, Gate R mapper run, Gate U audio window and the system fixture, with a per-subsystem summary' \
	  '  make nes_gate_w_system_check - gate_w_system.s (CPU, PPU, OAM DMA, joypad, APU, MMC3 together): event trace, frame CRC32, NMI/IRQ edges' \
	  '  make nes_gate_w_state_check - replay smoke ROM and check golden-state trace, frame CRC32, and NMI/IRQ edge counts' \
	  '  make nes_gate_u_window_check - Gate U APU bench and the 256-cycle pulse window, compared sample by sample' \
	  '  make nes_gate_w_record - regenerate every Gate W golden trace and manifest (only after a reviewed RTL change)' \
	  '  make nes_oam_dma_check- run directed OAM DMA transfer and stall checks' \
	  '  make nes_dmc_dma_check- run directed DMC fetch, stall, and open-bus checks' \
	  '  make nes_level_p_plus - run compatibility-focused regression checks plus ROM generation' \
	  '  make nes_cart_check   - run directed cart PRG RAM and mapper-0 PRG mirroring checks' \
	  '  make nes_mapper1_check - run directed mapper-1 MMC1 serial and PRG bank checks' \
	  '  make nes_mapper2_check- run directed mapper-2 UxROM PRG bank-switch checks' \
	  '  make nes_mapper4_integrated_check - generate and run the full-system Gate R MMC3 regression' \
	  '  make nes_rom NES_ROM=/path/to/rom.nes - generate $(IADTM_CONSOLE_DIR)/hdl/nes_cart_data.svh and $(IADTM_CONSOLE_DIR)/sw/out/nes_rom_manifest.txt' \
	  '  make nes_sim [NES_ROM=/path/to/rom.nes] - build/embed ROM and run NES-focused Verilator simulation' \
	  '  make nes_sim_smoke    - deterministic smoke ROM: reset vector + PC progress + RAM write checks' \
	  '  make nes_sim_video [NES_ROM=/path/to/rom.nes] [NES_VIDEO_CYCLES=N] - run simulation with VCD capture and render first VGA frame to PNG' \
	  '  make clean            - remove Verilator artifacts' \
	  '' \
	  'Variables:' \
	  '  NES_SRC=/path/to/src.[c|s]' \
	  '  NES_SRC_OUT=$(IADTM_CONSOLE_DIR)/sw/out/compiled.nes'
