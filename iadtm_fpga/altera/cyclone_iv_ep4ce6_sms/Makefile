PROJECT     := fpga_top
PROJECT_DIR := syn

# ----------------------------------------------------------------------
# EP4CE6 OpenOCD programming
# ----------------------------------------------------------------------
EP4CE6_USB_PATH := 3-2.3
EP4CE6_ID        := 0x020f10dd
OPENOCD_PATH     := ../../inc/openocd-usb-path
SVF              ?= syn/output_files/$(PROJECT).svf


#---------------------------------------------------------------------
# Verilator
#--
VERILATOR_BIN ?= verilator
VERILATOR   := env CXX=clang++ LINK=clang++ CXXFLAGS=-std=c++20 $(VERILATOR_BIN) --compiler clang -MAKEFLAGS 'CXX=clang++ LINK=clang++ CXXFLAGS=-std=c++20'

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_ROOT              := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IADTM_FPGA_DIRECTORY    := $(abspath $(IADTM_ROOT)/iadtm_fpga)

include $(abspath $(IADTM_FPGA_DIRECTORY)/inc/tools.mk)

QUARTUS     ?= $(QUARTUS_BIN)

ROM_HEX ?= sw/smoke_white.hex
SMS_ROM ?=
SMS_ROM_HEX ?= sw/out/sms_rom.hex
SMS_ROM_CONVERTER := sw/sms_tools/sms_rom_to_hex.py
CAP_FRAMES ?= 2
FRAME_DIR  ?= sw/out
FRAME_SCALE ?= 2
SDCC ?= sdcc
OBJCOPY ?= objcopy

CHECK_FRAMES ?= 24
CHECK_SIM_CYCLES ?= 26000000
CHECK_AFTER_FRAME ?= 6
MIN_MOTION_PX ?= 2
CHECK_BG_DIR ?= sw/out/check_bg
CHECK_SPRITE_DIR ?= sw/out/check_sprite
CHECK_BG_FRAMES ?= 96
CHECK_BG_SIM_CYCLES ?= 50000000
BALL_BG_HEX ?= sw/out/ball_bounce_bg.hex
BALL_SPRITE_HEX ?= sw/out/ball_bounce_sprite.hex
BALL_SPRITE_SLOT67_HEX ?= sw/out/ball_bounce_sprite_slot67.hex
BALL_SPRITE_SLOT1213_HEX ?= sw/out/ball_bounce_sprite_slot1213.hex
BALL_SPRITE_OVR_HEX ?= sw/out/ball_bounce_sprite_ovr.hex
BALL_SPRITE_COL_HEX ?= sw/out/ball_bounce_sprite_col.hex
BALL_SPRITE_OVR_READ_HEX ?= sw/out/ball_bounce_sprite_ovr_read.hex
CHECK_SPRITE_SLOT67_DIR ?= sw/out/check_sprite_slot67
CHECK_SPRITE_SLOT1213_DIR ?= sw/out/check_sprite_slot1213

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
	verilator_check_bg verilator_check_sprite verilator_check_sprite_slot67 verilator_check_sprite_slot1213 verilator_check_sprite_ovr verilator_check_sprite_col verilator_check_sprite_ovr_read verilator_check_all \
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
		hdl/sms_cpu_map.sv \
		hvl/sms_cpu_map_tb.sv

verilator_sim_map:
	$(VERILATOR) \
		--binary \
		--Wall \
		-Wno-fatal \
		-sv \
		--top-module sms_cpu_map_tb \
		hdl/sms_cpu_map.sv \
		hvl/sms_cpu_map_tb.sv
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
		hdl/sms_ram_dp.sv \
		$(IADTM_ROOT)/iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
		hdl/sms_cpu_map.sv \
		hdl/sms_vdp_regs.sv \
		hdl/sms_vdp_render.sv \
		hdl/sms_psg.sv \
		hdl/sms_fpga_top.sv \
		hvl/sms_fpga_top_tb.sv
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
		hdl/sms_ram_dp.sv \
		$(IADTM_ROOT)/iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
		hdl/sms_cpu_map.sv \
		hdl/sms_vdp_regs.sv \
		hdl/sms_vdp_render.sv \
		hdl/sms_psg.sv \
		hdl/sms_fpga_top.sv \
		hvl/sms_fpga_top_tb.sv
	mkdir -p $(FRAME_DIR)
	./obj_dir/Vsms_fpga_top_tb +rom_hex=$(ROM_HEX) +cap_frames=$(CAP_FRAMES) +sim_cycles=2000000 +frame_dir=$(FRAME_DIR)
	@echo "--- converting PPM to PNG ---"
	@python3 sw/sms_tools/sms_ppm_to_png.py \
		$(FRAME_DIR)/sms_frame_0.ppm \
		$(FRAME_DIR)/sms_frame_1.ppm \
		--scale $(FRAME_SCALE) 2>/dev/null || \
	    echo "INFO: Pillow not available; PPM frames are in $(FRAME_DIR)/"

verilator_sim_top_sms_frames: sms_rom_hex
	$(MAKE) verilator_sim_top_frames ROM_HEX="$(SMS_ROM_HEX)"

ball_bounce_bg_hex:
	mkdir -p sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_BG \
		-o sw/out/ball_bounce_bg.ihx sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary sw/out/ball_bounce_bg.ihx sw/out/ball_bounce_bg.sms
	python3 $(SMS_ROM_CONVERTER) sw/out/ball_bounce_bg.sms --output $(BALL_BG_HEX)

ball_bounce_sprite_hex:
	mkdir -p sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DFRAME_HOLD_TICKS=1u \
		-o sw/out/ball_bounce_sprite.ihx sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary sw/out/ball_bounce_sprite.ihx sw/out/ball_bounce_sprite.sms
	python3 $(SMS_ROM_CONVERTER) sw/out/ball_bounce_sprite.sms --output $(BALL_SPRITE_HEX)

ball_bounce_sprite_slot67_hex:
	mkdir -p sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_SLOT_BASE=6 -DFRAME_HOLD_TICKS=1u \
		-o sw/out/ball_bounce_sprite_slot67.ihx sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary sw/out/ball_bounce_sprite_slot67.ihx sw/out/ball_bounce_sprite_slot67.sms
	python3 $(SMS_ROM_CONVERTER) sw/out/ball_bounce_sprite_slot67.sms --output $(BALL_SPRITE_SLOT67_HEX)

ball_bounce_sprite_slot1213_hex:
	mkdir -p sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_SLOT_BASE=12 -DFRAME_HOLD_TICKS=1u \
		-o sw/out/ball_bounce_sprite_slot1213.ihx sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary sw/out/ball_bounce_sprite_slot1213.ihx sw/out/ball_bounce_sprite_slot1213.sms
	python3 $(SMS_ROM_CONVERTER) sw/out/ball_bounce_sprite_slot1213.sms --output $(BALL_SPRITE_SLOT1213_HEX)

ball_bounce_sprite_ovr_hex:
	mkdir -p sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_ACTIVE_COUNT=9 \
		-o sw/out/ball_bounce_sprite_ovr.ihx sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary sw/out/ball_bounce_sprite_ovr.ihx sw/out/ball_bounce_sprite_ovr.sms
	python3 $(SMS_ROM_CONVERTER) sw/out/ball_bounce_sprite_ovr.sms --output $(BALL_SPRITE_OVR_HEX)

ball_bounce_sprite_col_hex:
	mkdir -p sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_OVERLAP_MODE=1 -DSTATUS_READ_ONCE=1 \
		-o sw/out/ball_bounce_sprite_col.ihx sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary sw/out/ball_bounce_sprite_col.ihx sw/out/ball_bounce_sprite_col.sms
	python3 $(SMS_ROM_CONVERTER) sw/out/ball_bounce_sprite_col.sms --output $(BALL_SPRITE_COL_HEX)

ball_bounce_sprite_ovr_read_hex:
	mkdir -p sw/out
	$(SDCC) -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 -DBALL_MODE=BALL_MODE_SPRITE -DSPRITE_ACTIVE_COUNT=9 -DSTATUS_READ_ONCE=1 -DSTATUS_READ_PRELOOP=1 -DSTATUS_READ_PRELOOP_DELAY=50000u \
		-o sw/out/ball_bounce_sprite_ovr_read.ihx sw/ball_bounce.c
	$(OBJCOPY) -Iihex -Obinary sw/out/ball_bounce_sprite_ovr_read.ihx sw/out/ball_bounce_sprite_ovr_read.sms
	python3 $(SMS_ROM_CONVERTER) sw/out/ball_bounce_sprite_ovr_read.sms --output $(BALL_SPRITE_OVR_READ_HEX)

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

verilator_check_all: verilator_check_bg verilator_check_sprite verilator_check_sprite_slot67 verilator_check_sprite_slot1213 verilator_check_sprite_ovr verilator_check_sprite_col verilator_check_sprite_ovr_read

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
		hdl/sms_ram_dp.sv \
		$(IADTM_ROOT)/iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
		hdl/sms_cpu_map.sv \
		hdl/sms_vdp_regs.sv \
		hdl/sms_vdp_render.sv \
		hdl/sms_psg.sv \
		hdl/sms_fpga_top.sv \
		hvl/sms_fpga_top_tb.sv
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
	  '  make verilator_sim_top_rom ROM_HEX=sw/smoke_white.hex - run sms_fpga_top_tb with ROM preload' \
	  '  make sms_rom_hex SMS_ROM=/path/to/rom.sms - convert .sms to sw/out/sms_rom.hex' \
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
	  '  make verilator_check_bg - run BG-mode frame checker regression' \
	  '  make verilator_check_sprite - run sprite-mode frame checker regression' \
	  '  make verilator_check_sprite_slot67 - run sprite checker with active sprites in SAT slots 6/7' \
	  '  make verilator_check_sprite_slot1213 - run sprite checker with active sprites in SAT slots 12/13' \
	  '  make verilator_check_sprite_ovr - run sticky sprite-overflow status regression' \
	  '  make verilator_check_sprite_col - run sticky sprite-collision clear-on-read regression' \
	  '  make verilator_check_sprite_ovr_read - run sprite-overflow status-byte readback regression' \
	  '  make verilator_check_all - run both checker regressions' \
	  '  make verilator_sim_top_vcd ROM_HEX=... - build with --trace and dump sms_fpga_top_tb.vcd' \
	  '  make verilator_sim_top_sms_vcd SMS_ROM=/path/to/rom.sms - .sms convert + VCD dump' \
	  '  make clean              - remove Quartus and Verilator artifacts'
