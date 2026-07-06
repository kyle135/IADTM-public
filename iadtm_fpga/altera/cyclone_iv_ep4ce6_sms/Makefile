PROJECT     := fpga_top
PROJECT_DIR := syn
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

QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_PGM := $(QUARTUS)/quartus_pgm

CABLE       ?= USB-Blaster [5-2]
SOF_FILE    := $(PROJECT_DIR)/output_files/$(PROJECT).sof
PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf

.PHONY: all synth fit asm sta bit program clean help \
	verilator_lint_map verilator_sim_map verilator_sim_top_rom \
	sms_rom_hex verilator_sim_top_sms \
	verilator_sim_top_vcd verilator_sim_top_sms_vcd \
	verilator_sim_top_frames verilator_sim_top_sms_frames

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

program: $(SOF_FILE)
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG \
	    --operation="p;$(SOF_FILE)"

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
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_pkg.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_alu.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_bus_interface.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_control_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_instruction_decode.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_pc_control.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_register_file.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_writeback_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80.sv \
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
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_pkg.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_alu.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_bus_interface.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_control_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_instruction_decode.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_pc_control.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_register_file.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_writeback_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80.sv \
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

verilator_sim_top_vcd:
	$(VERILATOR) \
		--binary \
		--trace \
		--Wall \
		-Wno-fatal \
		-sv \
		--top-module sms_fpga_top_tb \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_pkg.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_alu.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_bus_interface.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_control_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_instruction_decode.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_pc_control.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_register_file.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80_writeback_unit.sv \
		$(IADTM_ROOT)/iadtm_ip/units/cpu/z80/hdl/z80.sv \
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
	  '  make program            - program .sof over JTAG cable' \
	  '  make verilator_lint_map - lint sms_cpu_map_tb' \
	  '  make verilator_sim_map  - build and run sms_cpu_map_tb' \
	  '  make verilator_sim_top_rom ROM_HEX=sw/smoke_white.hex - run sms_fpga_top_tb with ROM preload' \
	  '  make sms_rom_hex SMS_ROM=/path/to/rom.sms - convert .sms to sw/out/sms_rom.hex' \
	  '  make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms - convert .sms and run sms_fpga_top_tb' \
	  '  make verilator_sim_top_frames ROM_HEX=... CAP_FRAMES=2 - capture N PPM frames and convert to PNG' \
	  '  make verilator_sim_top_sms_frames SMS_ROM=/path/to/rom.sms - .sms + frame capture + PNG' \
	  '  make verilator_sim_top_vcd ROM_HEX=... - build with --trace and dump sms_fpga_top_tb.vcd' \
	  '  make verilator_sim_top_sms_vcd SMS_ROM=/path/to/rom.sms - .sms convert + VCD dump' \
	  '  make clean              - remove Quartus and Verilator artifacts'
