PROJECT     := fpga_top
PROJECT_DIR := syn

# ----------------------------------------------------------------------
# EP4CE6 OpenOCD programming
# ----------------------------------------------------------------------
EP4CE6_USB_PATH := 3-2.3
EP4CE6_ID        := 0x020f10dd
OPENOCD_PATH     := ../../../../inc/openocd-usb-path
SVF              ?= syn/output_files/$(PROJECT).svf


THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_ROOT              := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../../..)
IADTM_FPGA_DIRECTORY    := $(abspath $(IADTM_ROOT)/iadtm_fpga)
IADTM_CONSOLE_DIR       := $(abspath $(IADTM_ROOT)/iadtm_ip/units/consoles/sms)

# NOTE: included before the Verilator block below because inc/tools.mk exports its own
# $(VERILATOR) (resolved binary path, NAS toolchain first, else PATH). This file reuses
# that value as VERILATOR_BIN's default, then redefines $(VERILATOR) last as the fully
# compiler-wrapped invocation every target below actually calls -- if this include ran
# after that redefinition, its plain "export VERILATOR := ..." would silently clobber it
# right back down to a bare binary path with no CXX/-MAKEFLAGS wrapping at all.
include $(abspath $(IADTM_FPGA_DIRECTORY)/inc/tools.mk)

#---------------------------------------------------------------------
# Verilator
#--
VERILATOR_BIN      ?= $(VERILATOR)
VERILATOR_CXX      ?= g++
VERILATOR_COMPILER ?= gcc
# Extra verilator-internal Vtop.mk variables (space-separated NAME=value), e.g. on a
# toolchain without clang: VERILATOR_MAKEFLAGS_EXTRA='CFG_CXXFLAGS_PCH_I=-include'
# (older/GCC-targeted Verilator builds can otherwise mis-invoke the PCH compile step).
VERILATOR_MAKEFLAGS_EXTRA ?=
# unexport: VERILATOR_BIN is also the name of an internal env var read by the pip-installed
# verilator wrapper script itself (verilator/bin/verilator's verilator_bin() sub) to pick a
# binary *basename* relative to its own directory (e.g. verilator_bin vs verilator_bin_dbg).
# Since this variable is normally set on the `make` command line, GNU Make auto-exports it to
# every recipe's environment -- which, given our full absolute path (not a bare basename),
# makes the wrapper resolve $ENV{VERILATOR_BIN} back to itself and recurse into oblivion the
# moment it self-invokes for its internal `--get-supported` capability probe. unexport keeps
# the value usable below for $(VERILATOR) without ever leaking it into the child environment.
unexport VERILATOR_BIN
VERILATOR   := env CXX=$(VERILATOR_CXX) LINK=$(VERILATOR_CXX) CXXFLAGS=-std=c++20 $(VERILATOR_BIN) --compiler $(VERILATOR_COMPILER) -MAKEFLAGS 'CXX=$(VERILATOR_CXX) LINK=$(VERILATOR_CXX) CXXFLAGS=-std=c++20 $(VERILATOR_MAKEFLAGS_EXTRA)'

QUARTUS     ?= $(QUARTUS_BIN)

ROM_HEX ?= $(IADTM_CONSOLE_DIR)/sw/smoke_white.hex
SMS_ROM ?=
SMS_ROM_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/sms_rom.hex
SMS_ROM_CONVERTER := $(IADTM_CONSOLE_DIR)/sw/sms_tools/sms_rom_to_hex.py
CAP_FRAMES ?= 2
FRAME_DIR  ?= $(IADTM_CONSOLE_DIR)/sw/out
FRAME_SCALE ?= 2
SDCC ?= sdcc
OBJCOPY ?= objcopy

CHECK_FRAMES ?= 24
CHECK_SIM_CYCLES ?= 26000000
CHECK_AFTER_FRAME ?= 6
MIN_MOTION_PX ?= 2
CHECK_BG_DIR ?= $(IADTM_CONSOLE_DIR)/sw/out/check_bg
CHECK_SPRITE_DIR ?= $(IADTM_CONSOLE_DIR)/sw/out/check_sprite
CHECK_INTEGRATION_DIR ?= $(IADTM_CONSOLE_DIR)/sw/out/check_integration
CHECK_BG_FRAMES ?= 96
CHECK_BG_SIM_CYCLES ?= 50000000
BALL_BG_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_bg.hex
BALL_SPRITE_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite.hex
BALL_SPRITE_SLOT67_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot67.hex
BALL_SPRITE_SLOT1213_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot1213.hex
BALL_SPRITE_OVR_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr.hex
BALL_SPRITE_COL_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_col.hex
BALL_SPRITE_OVR_READ_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_read.hex
BALL_BORDER_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_border.hex
BALL_SPRITE_OVR_COL_READ_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_col_read.hex
BALL_HSCROLL_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hscroll.hex
BALL_HSI_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hsi.hex
BALL_VSCROLL_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vscroll.hex
BALL_VSI_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vsi.hex
BALL_LINE_INT_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_line_int.hex
BALL_SPRITE_SHIFT_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_shift.hex
BALL_LCB_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_lcb.hex
BALL_SPRITE_PRIORITY_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_priority.hex
BALL_INTEGRATION_HEX ?= $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_integration.hex
LINE_INT_FRAMES ?= 4
LINE_INT_TOTAL ?= 772
CHECK_SPRITE_SLOT67_DIR ?= $(IADTM_CONSOLE_DIR)/sw/out/check_sprite_slot67
CHECK_SPRITE_SLOT1213_DIR ?= $(IADTM_CONSOLE_DIR)/sw/out/check_sprite_slot1213

QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_STP := $(QUARTUS)/quartus_stp
QUARTUS_PGM := $(QUARTUS)/quartus_pgm

CABLE       ?= USB-Blaster [$(EP4CE6_USB_PATH)]
SOF_FILE    ?= $(PROJECT_DIR)/output_files/$(PROJECT).sof
PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf

.PHONY: all synth fit asm sta bit program clean help \
	verilator_lint_map verilator_sim_map verilator_sim_top_rom \
	sms_rom_hex verilator_sim_top_sms \
	verilator_sim_top_vcd verilator_sim_top_sms_vcd \
	verilator_sim_top_frames verilator_sim_top_sms_frames \
	ball_bounce_bg_hex ball_bounce_sprite_hex ball_bounce_sprite_slot67_hex ball_bounce_sprite_slot1213_hex ball_bounce_sprite_ovr_hex ball_bounce_sprite_col_hex ball_bounce_sprite_ovr_read_hex \
	ball_bounce_border_hex ball_bounce_sprite_ovr_col_read_hex \
	ball_bounce_hscroll_hex ball_bounce_hsi_hex ball_bounce_vscroll_hex ball_bounce_vsi_hex \
	ball_bounce_line_int_hex \
	ball_bounce_sprite_shift_hex ball_bounce_lcb_hex ball_bounce_sprite_priority_hex \
	ball_bounce_integration_hex \
	verilator_check_bg verilator_check_sprite verilator_check_sprite_slot67 verilator_check_sprite_slot1213 verilator_check_sprite_ovr verilator_check_sprite_col verilator_check_sprite_ovr_read verilator_check_all \
	verilator_check_border verilator_check_sprite_ovr_col_read \
	verilator_check_hscroll verilator_check_hsi verilator_check_vscroll verilator_check_vsi \
	verilator_check_line_int \
	verilator_check_sprite_shift verilator_check_lcb verilator_check_sprite_priority \
	verilator_check_integration \
	ocd_check_ep4ce6 debug_jtag_ep4ce6 quartus_check_ep4ce6 program_openocd
all: bit

synth: $(PROJECT_FILE)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

fit: $(PROJECT_FILE)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

asm: $(PROJECT_FILE)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

sta: $(PROJECT_FILE)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

bit: synth fit asm sta


ocd_check_ep4ce6:
	@log=$$(mktemp); \
	rc=0; \
	$(OPENOCD_PATH) $(EP4CE6_USB_PATH) \
		-f interface/altera-usb-blaster.cfg \
		-c "jtag newtap ep4ce6 tap -irlen 10 -ircapture 0x155 -irmask 0x3ff -expected-id $(EP4CE6_ID) -ignore-version" \
		-c "init" \
		-c "scan_chain" \
		-c "shutdown" >"$$log" 2>&1 || rc=$$?; \
	cat "$$log"; \
	if ! grep -Fqi "tap/device found: $(EP4CE6_ID)" "$$log"; then \
		echo "ERROR: EP4CE6 was not detected at $(EP4CE6_USB_PATH)."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	if [ "$$rc" -ne 0 ] || \
	   grep -Eq '^Error:|TAP auto[0-9]+\.tap|Unexpected idcode after end of chain|UNEXPECTED' "$$log"; then \
		echo "ERROR: EP4CE6 IDCODE was detected, but JTAG chain integrity failed."; \
		echo "OpenOCD is still auto-discovering phantom downstream TAPs."; \
		echo "Run 'make quartus_check_ep4ce6' to confirm whether Quartus still sees a clean single-device chain."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	rm -f "$$log"; \
	echo "EP4CE6 JTAG chain is ready."


debug_jtag_ep4ce6:
	$(QUARTUS_STP) -t debug_ep4ce6_chain.tcl $(EP4CE6_USB_PATH)


quartus_check_ep4ce6:
	@log=$$(mktemp); \
	if ! command -v jtagconfig >/dev/null 2>&1; then \
		echo "ERROR: jtagconfig not found in PATH."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	jtagconfig --debug >"$$log" 2>&1 || { \
		cat "$$log"; \
		echo "ERROR: jtagconfig --debug failed."; \
		rm -f "$$log"; \
		exit 1; \
	}; \
	cat "$$log"; \
	if ! grep -Fq "USB-Blaster [$(EP4CE6_USB_PATH)]" "$$log"; then \
		echo "ERROR: USB-Blaster [$(EP4CE6_USB_PATH)] was not enumerated by jtagconfig."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	if ! grep -Fq "020F10DD" "$$log"; then \
		echo "ERROR: EP4CE6 IDCODE 020F10DD was not reported by jtagconfig."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	if ! grep -Fq "Captured Bypass chain = (0) [1]" "$$log"; then \
		echo "ERROR: Quartus reports a non-single-bit JTAG bypass chain on $(EP4CE6_USB_PATH)."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	rm -f "$$log"; \
	echo "Quartus reports a clean single-device JTAG chain on $(EP4CE6_USB_PATH)."


program: quartus_check_ep4ce6
	@test -s "$(SOF_FILE)" || { \
		echo "ERROR: SOF file not found or empty: $(SOF_FILE)"; \
		echo "Build it first with: make bit"; \
		echo "Or override it with: make program SOF_FILE=/path/to/design.sof"; \
		exit 1; \
	}
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG \
	    --operation="p;$(SOF_FILE)"


program_openocd: ocd_check_ep4ce6
	@test -s "$(SVF)" || { \
		echo "ERROR: SVF file not found or empty: $(SVF)"; \
		echo "Specify it with: make program_openocd SVF=/path/to/design.svf"; \
		exit 1; \
	}
	@log=$$(mktemp); \
	rc=0; \
	$(OPENOCD_PATH) $(EP4CE6_USB_PATH) \
		-f interface/altera-usb-blaster.cfg \
		-c "jtag newtap ep4ce6 tap -irlen 10 -ircapture 0x155 -irmask 0x3ff -expected-id $(EP4CE6_ID) -ignore-version" \
		-c "init" \
		-c "svf {$(abspath $(SVF))} -quiet -progress" \
		-c "shutdown" >"$$log" 2>&1 || rc=$$?; \
	cat "$$log"; \
	if [ "$$rc" -ne 0 ] || \
	   grep -Eq '^Error:|UNEXPECTED' "$$log" || \
	   ! grep -Fqi "svf file programmed successfully" "$$log"; then \
		echo "ERROR: EP4CE6 programming failed."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	rm -f "$$log"; \
	echo "EP4CE6 programmed successfully from $(SVF)."

verilator_lint_map:
	$(VERILATOR) \
		--lint-only \
		--Wall \
		-Wno-fatal \
		-sv \
		--top-module sms_cpu_map_tb \
		$(IADTM_CONSOLE_DIR)/hdl/sms_wram.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hvl/sms_cpu_map_tb.sv

verilator_sim_map:
	$(VERILATOR) \
		--binary \
		--Wall \
		-Wno-fatal \
		-sv \
		--top-module sms_cpu_map_tb \
		$(IADTM_CONSOLE_DIR)/hdl/sms_wram.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hvl/sms_cpu_map_tb.sv
	./obj_dir/Vsms_cpu_map_tb

verilator_sim_top_rom:
	$(VERILATOR) \
		--binary \
		--Wall \
		-Wno-fatal \
		-sv \
		--top-module sms_fpga_top_tb \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_pkg.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_alu.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_bus_interface.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_control_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_instruction_decode.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_pc_control.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_register_file.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_writeback_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80.sv \
		$(IADTM_ROOT)/iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_ram_dp.sv \
		$(IADTM_ROOT)/iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vdp_regs.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_wram.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vram.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vdp_render.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_psg.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms.sv \
		$(IADTM_CONSOLE_DIR)/hvl/sms_fpga_top_tb.sv
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(ROM_HEX)

sms_rom_hex:
	@if [ -z "$(SMS_ROM)" ]; then \
		echo "ERROR: set SMS_ROM=/path/to/rom.sms"; \
		exit 2; \
	fi
	python3 $(SMS_ROM_CONVERTER) "$(SMS_ROM)" --output "$(SMS_ROM_HEX)"

verilator_sim_top_sms: sms_rom_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX="$(SMS_ROM_HEX)"

verilator_sim_top_frames:
	$(VERILATOR) \
		--binary \
		--Wall \
		-Wno-fatal \
		-sv \
		--top-module sms_fpga_top_tb \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_pkg.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_alu.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_bus_interface.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_control_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_instruction_decode.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_pc_control.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_register_file.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_writeback_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80.sv \
		$(IADTM_ROOT)/iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_ram_dp.sv \
		$(IADTM_ROOT)/iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vdp_regs.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_wram.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vram.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vdp_render.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_psg.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms.sv \
		$(IADTM_CONSOLE_DIR)/hvl/sms_fpga_top_tb.sv
	mkdir -p $(FRAME_DIR)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(ROM_HEX) +cap_frames=$(CAP_FRAMES) +sim_cycles=2000000 +frame_dir=$(FRAME_DIR)
	@echo "--- converting PPM to PNG ---"
	@python3 $(IADTM_CONSOLE_DIR)/sw/sms_tools/sms_ppm_to_png.py \
		$(FRAME_DIR)/sms_frame_0.ppm \
		$(FRAME_DIR)/sms_frame_1.ppm \
		--scale $(FRAME_SCALE) 2>/dev/null || \
	    echo "INFO: Pillow not available; PPM frames are in $(FRAME_DIR)/"

verilator_sim_top_sms_frames: sms_rom_hex
	$(MAKE) verilator_sim_top_frames ROM_HEX="$(SMS_ROM_HEX)"

ball_bounce_bg_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_BG \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_bg.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_bg.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_bg.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_bg.sms --output $(BALL_BG_HEX)

ball_bounce_sprite_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DFRAME_HOLD_TICKS=1u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite.sms --output $(BALL_SPRITE_HEX)

ball_bounce_sprite_slot67_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_SLOT_BASE=6 -DFRAME_HOLD_TICKS=1u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot67.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot67.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot67.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot67.sms --output $(BALL_SPRITE_SLOT67_HEX)

ball_bounce_sprite_slot1213_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_SLOT_BASE=12 -DFRAME_HOLD_TICKS=1u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot1213.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot1213.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot1213.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_slot1213.sms --output $(BALL_SPRITE_SLOT1213_HEX)

ball_bounce_sprite_ovr_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_ACTIVE_COUNT=9 \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr.sms --output $(BALL_SPRITE_OVR_HEX)

ball_bounce_sprite_col_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_OVERLAP_MODE=1 -DSTATUS_READ_ONCE=1 \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_col.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_col.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_col.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_col.sms --output $(BALL_SPRITE_COL_HEX)

ball_bounce_sprite_ovr_read_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_ACTIVE_COUNT=9 -DSTATUS_READ_ONCE=1 -DSTATUS_READ_PRELOOP=1 -DSTATUS_READ_PRELOOP_DELAY=50000u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_read.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_read.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_read.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_read.sms --output $(BALL_SPRITE_OVR_READ_HEX)

verilator_check_bg: ball_bounce_bg_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_BG_HEX)
	mkdir -p $(CHECK_BG_DIR)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_BG_HEX) +cap_frames=$(CHECK_BG_FRAMES) +sim_cycles=$(CHECK_BG_SIM_CYCLES) +frame_dir=$(CHECK_BG_DIR) +check_frames +check_after_frame=$(CHECK_AFTER_FRAME) +min_motion_px=$(MIN_MOTION_PX)

verilator_check_sprite: ball_bounce_sprite_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_HEX)
	mkdir -p $(CHECK_SPRITE_DIR)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_HEX) +cap_frames=$(CHECK_FRAMES) +sim_cycles=$(CHECK_SIM_CYCLES) +frame_dir=$(CHECK_SPRITE_DIR) +check_frames +check_after_frame=$(CHECK_AFTER_FRAME) +min_motion_px=$(MIN_MOTION_PX)

verilator_check_sprite_slot67: ball_bounce_sprite_slot67_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_SLOT67_HEX)
	mkdir -p $(CHECK_SPRITE_SLOT67_DIR)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_SLOT67_HEX) +cap_frames=$(CHECK_FRAMES) +sim_cycles=$(CHECK_SIM_CYCLES) +frame_dir=$(CHECK_SPRITE_SLOT67_DIR) +check_frames +check_after_frame=$(CHECK_AFTER_FRAME) +min_motion_px=$(MIN_MOTION_PX)

verilator_check_sprite_slot1213: ball_bounce_sprite_slot1213_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_SLOT1213_HEX)
	mkdir -p $(CHECK_SPRITE_SLOT1213_DIR)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_SLOT1213_HEX) +cap_frames=$(CHECK_FRAMES) +sim_cycles=$(CHECK_SIM_CYCLES) +frame_dir=$(CHECK_SPRITE_SLOT1213_DIR) +check_frames +check_after_frame=$(CHECK_AFTER_FRAME) +min_motion_px=$(MIN_MOTION_PX)

verilator_check_sprite_ovr: ball_bounce_sprite_ovr_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_OVR_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_OVR_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) +expect_status_ovr

verilator_check_sprite_col: ball_bounce_sprite_col_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_COL_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_COL_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) +expect_status_col +expect_status_col_clear +expect_status_read_mask=96 +expect_status_read_value=32

verilator_check_sprite_ovr_read: ball_bounce_sprite_ovr_read_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_OVR_READ_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_OVR_READ_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) +expect_status_ovr +expect_status_bus_mask=96 +expect_status_bus_value=64

ball_bounce_border_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_BG -DBORDER_TEST=1 \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_border.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_border.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_border.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_border.sms --output $(BALL_BORDER_HEX)

# Border color regression: reg7=0x01 selects CRAM[17], set to sms_rgb2(2,1,0)=0x06
# -> R channel bits[1:0]=2 (0xB2), G channel bits[3:2]=1 (0x5B), B channel bits[5:4]=0 (0x00),
# per f_sms_ch2_to_u8() in sms_vdp_render.sv. Sampled at (h=32,v=240): inside i_active_video,
# left of SMS_XOFF=64 so guaranteed outside the centered SMS window on every line.
verilator_check_border: ball_bounce_border_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_BORDER_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_BORDER_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_pixel +expect_pixel_h=32 +expect_pixel_v=240 \
		+expect_pixel_r=178 +expect_pixel_g=91 +expect_pixel_b=0

ball_bounce_sprite_ovr_col_read_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_ACTIVE_COUNT=9 -DSPRITE_OVERLAP_MODE=1 -DSTATUS_READ_ONCE=1 \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_col_read.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_col_read.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_col_read.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_ovr_col_read.sms --output $(BALL_SPRITE_OVR_COL_READ_HEX)

# Proves overflow AND collision are both pending simultaneously (9 overlapping sprites on
# one line) and BOTH clear from the single status read sms_vdp_regs.sv already performs
# atomically (see the one "if (i_vdp_ctrl_rd)" branch clearing r_status_ovr/col/vblank
# together) -- this is a regression-coverage gap, not an RTL fix (item 2 was already correct).
# Uses STATUS_READ_ONCE alone (not STATUS_READ_PRELOOP): the PRELOOP path was found, while
# validating this target, to never produce a ctrl-port read the testbench can detect --
# confirmed pre-existing and independent of BALL_MODE/SPRITE_ACTIVE_COUNT/OVERLAP_MODE (it
# reproduces with defaults and no overlap), so it's a latent bug in ball_bounce.c's
# STATUS_READ_PRELOOP block or its interaction with sdcc-generated code, not something
# introduced here. ball_bounce_sprite_ovr_read_hex (pre-existing) also sets
# STATUS_READ_PRELOOP=1 but only asserts on the live status bus value, not on a detected
# read pulse, so it never exercised this path either. Not fixed here (out of scope for
# this change) -- STATUS_READ_ONCE alone is proven reliable (verilator_check_sprite_col
# already relies on it) and sufficient for what this target needs to prove.
verilator_check_sprite_ovr_col_read: ball_bounce_sprite_ovr_col_read_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_OVR_COL_READ_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_OVR_COL_READ_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_status_ovr +expect_status_col +expect_status_ovr_clear +expect_status_col_clear

ball_bounce_hscroll_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_STATIC_BG -DTILE_ROW=12u -DTILE_COL=15u -DHSCROLL_TEST_VALUE=8u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hscroll.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hscroll.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hscroll.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hscroll.sms --output $(BALL_HSCROLL_HEX)

# Steady-state H-scroll regression: tile 1 stored at name-table (row=12,col=15); pattern
# row 3 (0x7F on plane1) is opaque (color index 2, mid blue) across tile-relative columns
# 1-7. With reg8=8 the apparent screen position shifts LEFT by 8px (c_scr_x = c_sms_x +
# r_hscroll_latched), so tile-relative column 4 (absolute map x=124) appears at screen
# x=116 (VGA h=64+2*116=296), SMS y=99 (VGA v=48+2*99=246). Mid blue CRAM[2] =
# sms_rgb2(0,1,2) -> RGB (0,91,178) via f_sms_ch2_to_u8() in sms_vdp_render.sv.
# NOTE: this proves scroll math in steady state, not the mid-line tear boundary itself
# (reg8 is written once, before the first frame, and never changed again).
verilator_check_hscroll: ball_bounce_hscroll_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_HSCROLL_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_HSCROLL_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_pixel +expect_pixel_h=296 +expect_pixel_v=246 \
		+expect_pixel_r=0 +expect_pixel_g=91 +expect_pixel_b=178

ball_bounce_hsi_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_STATIC_BG -DTILE_ROW=1u -DTILE_COL=15u -DHSCROLL_TEST_VALUE=8u -DVDP_REG0_VALUE=0x44u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hsi.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hsi.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hsi.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_hsi.sms --output $(BALL_HSI_HEX)

# HSI regression: same tile pattern, placed at name-table row=1 (SMS y=8..15, inside the
# top-2-character-row HSI band) with reg0 bit6 (HSI, value 0x44=0x04|0x40) set. Despite
# reg8=8, the tile must stay at its UNSCROLLED position because c_hsi_active forces +0
# scroll for SMS y<16: tile-relative column 4 stays at absolute/screen x=124
# (VGA h=64+2*124=312), SMS y=11 (VGA v=48+2*11=70).
verilator_check_hsi: ball_bounce_hsi_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_HSI_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_HSI_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_pixel +expect_pixel_h=312 +expect_pixel_v=70 \
		+expect_pixel_r=0 +expect_pixel_g=91 +expect_pixel_b=178

ball_bounce_vscroll_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_STATIC_BG -DTILE_ROW=12u -DTILE_COL=5u -DVSCROLL_TEST_VALUE=8u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vscroll.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vscroll.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vscroll.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vscroll.sms --output $(BALL_VSCROLL_HEX)

# Steady-state V-scroll regression: tile 1 at name-table (row=12,col=5), well left of the
# VSI band. Pattern row 3 (map y=99) is opaque at tile-relative column 4 (map x=44). With
# reg9=8 the apparent screen position shifts UP by 8px (c_raw_y = c_sms_y + r_vscroll_latched),
# so screen y=91 (VGA v=48+2*91=230) now shows it; screen x=44 unchanged (VGA h=64+2*44=152).
verilator_check_vscroll: ball_bounce_vscroll_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_VSCROLL_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_VSCROLL_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_pixel +expect_pixel_h=152 +expect_pixel_v=230 \
		+expect_pixel_r=0 +expect_pixel_g=91 +expect_pixel_b=178

ball_bounce_vsi_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_STATIC_BG -DTILE_ROW=12u -DTILE_COL=24u -DVSCROLL_TEST_VALUE=8u -DVDP_REG0_VALUE=0x84u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vsi.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vsi.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vsi.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_vsi.sms --output $(BALL_VSI_HEX)

# VSI regression: tile at name-table col=24 (the first of the rightmost 8 VSI columns,
# map x=196 >= 192) with reg0 bit7 (VSI, value 0x84=0x04|0x80) set. Despite reg9=8, the
# tile must stay at its UNSCROLLED row because c_vsi_active forces +0 V-scroll for
# c_sms_x>=192: screen (x=196,y=99) -> VGA h=64+2*196=456, VGA v=48+2*99=246.
verilator_check_vsi: ball_bounce_vsi_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_VSI_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_VSI_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_pixel +expect_pixel_h=456 +expect_pixel_v=246 \
		+expect_pixel_r=0 +expect_pixel_g=91 +expect_pixel_b=178

ball_bounce_line_int_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DVDP_REG0_VALUE=0x14u -DLINE_INT_REG10_VALUE=0x00u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_line_int.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_line_int.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_line_int.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_line_int.sms --output $(BALL_LINE_INT_HEX)

# Line-counter reload/decrement-window regression: reg10=0 fires a line interrupt on every
# line in the decrement window (active display + the one line right after it). Per the
# documented VDP behavior that window is 193 SMS lines/frame (192 active + 1), so
# LINE_INT_TOTAL defaults to LINE_INT_FRAMES*193 = 772 over 4 frames -- overridable since
# this exact count should be (and was, per the implementer's notes) reconfirmed by actually
# running the sim rather than trusted from the arithmetic alone. reg0=0x14 also sets IE1
# (bit4) so +expect_no_cpu_line_int is meaningfully exercised (the internal counter in
# +expect_line_int_total keeps counting regardless of IE1; this is the IE1-gated path).
verilator_check_line_int: ball_bounce_line_int_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_LINE_INT_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_LINE_INT_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_line_int_frames=$(LINE_INT_FRAMES) +expect_line_int_total=$(LINE_INT_TOTAL)

ball_bounce_sprite_shift_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_ACTIVE_COUNT=1u -DSPRITE_STATIC=1 -DSPRITE_INIT_X=8u -DVDP_REG0_VALUE=0x0Cu \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_shift.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_shift.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_shift.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_shift.sms --output $(BALL_SPRITE_SHIFT_HEX)

# Sprite Shift (reg0 bit3, value 0x0C=0x04|0x08) regression: one static sprite (slot 0,
# tile 2 -- an even tile number, self-consistent under 8x16 addressing) at hpos=8. Tile 2
# row 3 (0xFF, fully opaque) is at SMS y=96+3=99. With SS engaged the effective footprint
# shifts to [hpos-8,hpos)=[0,8); tile-relative column 4 lands at screen x=4 (VGA
# h=64+2*4=72), which would show background (not this sprite) if SS were unimplemented.
# Color index 2 (medium blue, CRAM[18]) -> RGB (0,0,178) via f_sms_ch2_to_u8().
verilator_check_sprite_shift: ball_bounce_sprite_shift_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_SHIFT_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_SHIFT_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_pixel +expect_pixel_h=72 +expect_pixel_v=246 \
		+expect_pixel_r=0 +expect_pixel_g=0 +expect_pixel_b=178

ball_bounce_lcb_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_STATIC_BG -DTILE_COL=0u -DVDP_REG0_VALUE=0x24u -DBORDER_TEST=1 \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_lcb.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_lcb.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_lcb.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_lcb.sms --output $(BALL_LCB_HEX)

# Left Column Blank (reg0 bit5, value 0x24=0x04|0x20) regression: BG tile placed at
# name-table column 0 (SMS x 0..7, inside the blanked band) with BORDER_TEST=1 giving a
# distinctive non-black border color. Tile-relative column 2 (map x=2, SMS y=99) would
# normally show the tile's mid-blue, but LCB must blank it to the border color instead:
# RGB (178,91,0) at VGA (h=64+2*2=68, v=48+2*99=246) -- same border color/math as
# verilator_check_border.
verilator_check_lcb: ball_bounce_lcb_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_LCB_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_LCB_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_pixel +expect_pixel_h=68 +expect_pixel_v=246 \
		+expect_pixel_r=178 +expect_pixel_g=91 +expect_pixel_b=0

ball_bounce_sprite_priority_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_OVERLAP_MODE=1 -DSPRITE_SOLID_TILES=1 -DSPRITE_STATIC=1 \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_priority.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_priority.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_priority.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_sprite_priority.sms --output $(BALL_SPRITE_PRIORITY_HEX)

# Sprite priority regression: 2 sprites (default SPRITE_ACTIVE_COUNT), fully overlapped at
# the same X (SPRITE_OVERLAP_MODE=1), each a solid tile in a DIFFERENT color (slot 0 =
# tile 4, color index 2 -> RGB (0,0,178); slot 1 = tile 6, color index 1 -> RGB (0,0,91)).
# Real hardware (and this RTL's c_spr_sel) has the LOWER-index sprite win an opaque-pixel
# conflict, so the overlap must show slot 0's color, not slot 1's. Sampled at SMS
# (x=124,y=99) -> VGA (h=64+2*124=312, v=48+2*99=246).
verilator_check_sprite_priority: ball_bounce_sprite_priority_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_SPRITE_PRIORITY_HEX)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_SPRITE_PRIORITY_HEX) +sim_cycles=$(CHECK_SIM_CYCLES) \
		+expect_pixel +expect_pixel_h=312 +expect_pixel_v=246 \
		+expect_pixel_r=0 +expect_pixel_g=0 +expect_pixel_b=178

ball_bounce_integration_hex:
	mkdir -p $(IADTM_CONSOLE_DIR)/sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_OVERLAP_MODE=1 -DVDP_REG0_VALUE=0xFCu -DLINE_INT_REG10_VALUE=0x08u -DFRAME_HOLD_TICKS=1u \
		-o $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_integration.ihx $(IADTM_CONSOLE_DIR)/sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_integration.ihx $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_integration.sms
	python3 $(SMS_ROM_CONVERTER) $(IADTM_CONSOLE_DIR)/sw/out/ball_bounce_integration.sms --output $(BALL_INTEGRATION_HEX)

# Integration smoke test (item 4): combines everything from Phases 1-6 in one run rather
# than proving any one of them again -- reg0=0xFC (HSI+VSI+SS+LCB+IE1 all set at once),
# reg10=8 (frequent but not maximal line interrupts), and 2 overlapping moving sprites
# (drives the priority mux under real motion, not a static frame). Pass criterion is the
# existing frame-capture motion checker only (proves the design still renders and animates
# coherently with every feature engaged simultaneously) -- NOT combined with
# +expect_status_*/+expect_pixel: FRAME_CAPTURE's initial block calls $finish directly
# once capture completes ($(IADTM_CONSOLE_DIR)/hvl/sms_fpga_top_tb.sv ~line 172), which can end the simulation
# before STIMULUS's own post-loop checks run, so mixing the two mechanisms in one run is
# an untested combination this target deliberately avoids. Per-feature correctness is
# already proven by the dedicated targets above.
verilator_check_integration: ball_bounce_integration_hex
	$(MAKE) verilator_sim_top_rom ROM_HEX=$(BALL_INTEGRATION_HEX)
	mkdir -p $(CHECK_INTEGRATION_DIR)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(BALL_INTEGRATION_HEX) +cap_frames=$(CHECK_FRAMES) +sim_cycles=$(CHECK_SIM_CYCLES) +frame_dir=$(CHECK_INTEGRATION_DIR) +check_frames +check_after_frame=$(CHECK_AFTER_FRAME) +min_motion_px=$(MIN_MOTION_PX)

verilator_check_all: verilator_check_bg verilator_check_sprite verilator_check_sprite_slot67 verilator_check_sprite_slot1213 verilator_check_sprite_ovr verilator_check_sprite_col verilator_check_sprite_ovr_read verilator_check_border verilator_check_sprite_ovr_col_read verilator_check_hscroll verilator_check_hsi verilator_check_vscroll verilator_check_vsi verilator_check_line_int verilator_check_sprite_shift verilator_check_lcb verilator_check_sprite_priority verilator_check_integration

verilator_sim_top_vcd:
	$(VERILATOR) \
		--binary \
		--trace \
		--Wall \
		-Wno-fatal \
		-sv \
		--top-module sms_fpga_top_tb \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_pkg.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_alu.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_bus_interface.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_control_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_instruction_decode.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_pc_control.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_register_file.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80_writeback_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/zil_z80/hdl/z80.sv \
		$(IADTM_ROOT)/iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_ram_dp.sv \
		$(IADTM_ROOT)/iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_cpu_map.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vdp_regs.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_wram.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vram.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_vdp_render.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms_psg.sv \
		$(IADTM_CONSOLE_DIR)/hdl/sms.sv \
		$(IADTM_CONSOLE_DIR)/hvl/sms_fpga_top_tb.sv
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(ROM_HEX) +vcd +vcdfile=sms_fpga_top_tb.vcd +sim_cycles=1500000


verilator_sim_top_sms_vcd: sms_rom_hex
	$(MAKE) verilator_sim_top_vcd ROM_HEX="$(SMS_ROM_HEX)"

clean:
	rm -rf $(PROJECT_DIR)/db
	rm -rf $(PROJECT_DIR)/incremental_db
	rm -rf $(PROJECT_DIR)/output_files
	rm -f  $(PROJECT_DIR)/*.rpt
	rm -f  $(PROJECT_DIR)/*.smsg
	rm -f  *.log *.timestamp
	rm -rf obj_dir

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make bit                - full Quartus compile (synth/fit/asm/sta)' \
	  '  make quartus_check_ep4ce6 - verify Quartus sees a clean single-device JTAG chain' \
	  '  make program            - program .sof over Quartus JTAG' \
	  '  make program_openocd    - program .svf over OpenOCD (debug/fallback path)' \
	  '  make verilator_lint_map - lint sms_cpu_map_tb' \
	  '  make verilator_sim_map  - build and run sms_cpu_map_tb' \
	  '  make verilator_sim_top_rom ROM_HEX=$(IADTM_CONSOLE_DIR)/sw/smoke_white.hex - run sms_fpga_top_tb with ROM preload' \
	  '  make sms_rom_hex SMS_ROM=/path/to/rom.sms - convert .sms to $(IADTM_CONSOLE_DIR)/sw/out/sms_rom.hex' \
	  '  make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms - convert .sms and run sms_fpga_top_tb' \
	  '  make verilator_sim_top_frames ROM_HEX=... CAP_FRAMES=2 - capture N PPM frames and convert to PNG' \
	  '  make verilator_sim_top_sms_frames SMS_ROM=/path/to/rom.sms - .sms + frame capture + PNG' \
	  '  make ball_bounce_bg_hex - build BG-mode bouncing-ball ROM + hex' \
	  '  make ball_bounce_sprite_hex - build sprite-mode bouncing-ball ROM + hex' \
	  '  make ball_bounce_sprite_slot67_hex - build sprite-mode ROM with active sprites in SAT slots 6/7' \
	  '  make ball_bounce_sprite_slot1213_hex - build sprite-mode ROM with active sprites in SAT slots 12/13' \
	  '  make ball_bounce_sprite_ovr_hex - build sprite-mode ROM that activates 9 sprites on one line' \
	  '  make ball_bounce_sprite_col_hex - build sprite-mode ROM that overlaps sprites and performs one status read' \
	  '  make ball_bounce_sprite_ovr_read_hex - build sprite-mode ROM that activates 9 sprites and performs one status read' \
	  '  make ball_bounce_border_hex - build BG-mode ROM that sets reg7 + CRAM[17] for the border-color regression' \
	  '  make ball_bounce_sprite_ovr_col_read_hex - build sprite-mode ROM with 9 overlapping sprites + one status read' \
	  '  make ball_bounce_hscroll_hex - build static-BG ROM with a nonzero horizontal scroll value' \
	  '  make ball_bounce_hsi_hex - build static-BG ROM exercising the H-scroll-inhibit band' \
	  '  make ball_bounce_vscroll_hex - build static-BG ROM with a nonzero vertical scroll value' \
	  '  make ball_bounce_vsi_hex - build static-BG ROM exercising the V-scroll-inhibit band' \
	  '  make ball_bounce_line_int_hex - build ROM with reg10=0 and IE1 set for the line-interrupt regression' \
	  '  make ball_bounce_sprite_shift_hex - build sprite-mode ROM exercising Sprite Shift (reg0 bit3)' \
	  '  make ball_bounce_lcb_hex - build static-BG ROM exercising Left Column Blank (reg0 bit5)' \
	  '  make ball_bounce_sprite_priority_hex - build sprite-mode ROM with two fully-overlapped, distinctly-colored sprites' \
	  '  make ball_bounce_integration_hex - build ROM combining reg0/reg10/sprite features for the integration smoke test' \
	  '  make verilator_check_bg - run BG-mode frame checker regression' \
	  '  make verilator_check_sprite - run sprite-mode frame checker regression' \
	  '  make verilator_check_sprite_slot67 - run sprite checker with active sprites in SAT slots 6/7' \
	  '  make verilator_check_sprite_slot1213 - run sprite checker with active sprites in SAT slots 12/13' \
	  '  make verilator_check_sprite_ovr - run sticky sprite-overflow status regression' \
	  '  make verilator_check_sprite_col - run sticky sprite-collision clear-on-read regression' \
	  '  make verilator_check_sprite_ovr_read - run sprite-overflow status-byte readback regression' \
	  '  make verilator_check_border - run reg7/border-color pixel regression' \
	  '  make verilator_check_sprite_ovr_col_read - run overflow+collision atomic-clear-on-read regression' \
	  '  make verilator_check_hscroll - run steady-state horizontal-scroll pixel regression' \
	  '  make verilator_check_hsi - run horizontal-scroll-inhibit band regression' \
	  '  make verilator_check_vscroll - run steady-state vertical-scroll pixel regression' \
	  '  make verilator_check_vsi - run vertical-scroll-inhibit band regression' \
	  '  make verilator_check_line_int - run line-counter reload/decrement-window regression' \
	  '  make verilator_check_sprite_shift - run Sprite Shift pixel regression' \
	  '  make verilator_check_lcb - run Left Column Blank pixel regression' \
	  '  make verilator_check_sprite_priority - run sprite overlap priority-order regression' \
	  '  make verilator_check_integration - run the combined-feature integration smoke test' \
	  '  make verilator_check_all - run all checker regressions' \
	  '  make verilator_sim_top_vcd ROM_HEX=... - build with --trace and dump sms_fpga_top_tb.vcd' \
	  '  make verilator_sim_top_sms_vcd SMS_ROM=/path/to/rom.sms - .sms convert + VCD dump' \
	  '  make clean              - remove Quartus and Verilator artifacts'
