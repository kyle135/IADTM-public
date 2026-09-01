PROJECT := fpga_top
PROJECT_DIR := syn
export CCACHE_DISABLE ?= 1

THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_DIRECTORY := $(dir $(abspath $(THIS_MAKEFILE)))
IADTM_ROOT := $(abspath $(THIS_DIRECTORY)/../../../..)
IADTM_FPGA := $(IADTM_ROOT)/iadtm_fpga
IADTM_CONSOLE_DIR := $(abspath $(IADTM_ROOT)/iadtm_ip/units/consoles/tg16)
HUC6280_HDL := $(IADTM_ROOT)/iadtm_ip/units/cpu/huc_6280/hdl
VGA_HDL := $(IADTM_ROOT)/iadtm_ip/units/display/vga/hdl
MEMORY_HDL := $(IADTM_ROOT)/iadtm_ip/units/memory/simple_dual_port_memory/hdl
TRUE_DUAL_PORT_MEMORY := $(IADTM_ROOT)/iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv

include $(IADTM_FPGA)/inc/tools.mk

QUARTUS ?= $(QUARTUS_BIN)
ROM_HEX ?= $(abspath $(IADTM_CONSOLE_DIR)/sw/huc6280_system_smoke.hex)
STRICT_CHECKS ?= 1
SIM_PLUSARGS ?=
TG16_CART_HEX ?= $(abspath $(IADTM_CONSOLE_DIR)/sw/huc6280_system_smoke.hex)
TG16_ROM ?=
TG16_ROM_HEX ?= $(abspath $(IADTM_CONSOLE_DIR)/sw/out/tg16_rom.hex)
TG16_ROM_MANIFEST ?= $(abspath $(IADTM_CONSOLE_DIR)/sw/out/tg16_rom_manifest.txt)
TG16_ROM_CONVERTER := $(IADTM_CONSOLE_DIR)/sw/tg16_tools/tg16_rom_to_hex.py
TG16_TRACE_SHA256 := 7526b72df07a72987e653d9e31a7ac7139d17dba251c5c6fa2947c2d9e4536b9

HUC6280_SOURCES := \
	$(HUC6280_HDL)/huc_6280_regs.sv \
	$(HUC6280_HDL)/huc_6280_inst.sv \
	$(HUC6280_HDL)/huc_6280_core.sv \
	$(HUC6280_HDL)/huc_6280_mmu.sv \
	$(HUC6280_HDL)/huc_6280_timer.sv \
	$(HUC6280_HDL)/huc_6280_psg.sv \
	$(HUC6280_HDL)/huc_6280_gpio.sv \
	$(HUC6280_HDL)/huc6280.sv

.PHONY: all verilator_lint verilator_lint_top verilator_sim \
	verilator_sim_clocking verilator_sim_wram_mirror verilator_sim_cart verilator_sim_cart_rom verilator_sim_external_cart \
	verilator_sim_controller \
	verilator_sim_vdc verilator_sim_vdc_timing_dma verilator_sim_bg_renderer verilator_sim_sprite_renderer verilator_sim_vce verilator_sim_psg \
	verilator_sim_bus_control verilator_sim_video_bus verilator_sim_cpu_interrupts verilator_sim_integrated_demo \
	verilator_sim_hucard_compat test_tg16_rom_converter verilator_sim_trace_parity generate_tg16_trace \
	verilator_sim_board_top verify_tg16_release tg16_gate_p_preflight \
	tg16_gate_a tg16_gate_b tg16_gate_d tg16_gate_e tg16_gate_f tg16_gate_g tg16_gate_h tg16_gate_i tg16_gate_j tg16_gate_k tg16_gate_l tg16_gate_m tg16_gate_n tg16_gate_o \
	tg16_rom_hex \
	synth fit asm sta bit clean

all: verilator_sim

verilator_lint:
	$(VERILATOR) --lint-only --Wall -Wno-fatal -sv --timing \
		--top-module tg16_system_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_system_tb.sv

verilator_lint_top:
	$(VERILATOR) --lint-only --Wall -Wno-fatal -sv --timing \
		--top-module tg16 \
		$(HUC6280_SOURCES) $(VGA_HDL)/vga_syn_counters.sv \
		$(MEMORY_HDL)/simple_dual_port_memory.sv $(TRUE_DUAL_PORT_MEMORY) $(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_controller_port.sv $(IADTM_CONSOLE_DIR)/hdl/tg16_vdc.sv $(IADTM_CONSOLE_DIR)/hdl/tg16_vce.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_board_io.sv $(IADTM_CONSOLE_DIR)/hdl/tg16.sv

verilator_sim:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16 --top-module tg16_system_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_system_tb.sv
	./obj_dir_tg16/Vtg16_system_tb +STRICT_CHECKS=$(STRICT_CHECKS) $(SIM_PLUSARGS)

verilator_sim_clocking:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_clocking --top-module tg16_clocking_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_clocking_tb.sv
	./obj_dir_tg16_clocking/Vtg16_clocking_tb

verilator_sim_wram_mirror:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_wram --top-module tg16_wram_mirror_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_wram_mirror_tb.sv
	./obj_dir_tg16_wram/Vtg16_wram_mirror_tb

verilator_sim_cart:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing -GCARTRIDGE_HEX=\"$(TG16_CART_HEX)\" \
		--Mdir obj_dir_tg16_cart --top-module tg16_cart_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_cart_tb.sv
	./obj_dir_tg16_cart/Vtg16_cart_tb

verilator_sim_cart_rom:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing -GCARTRIDGE_HEX=\"$(TG16_ROM_HEX)\" \
		--Mdir obj_dir_tg16_cart_smoke --top-module tg16_cart_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_cart_tb.sv
	./obj_dir_tg16_cart_smoke/Vtg16_cart_tb

verilator_sim_external_cart:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_external_cart --top-module tg16_external_cart_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_external_cart_tb.sv
	./obj_dir_tg16_external_cart/Vtg16_external_cart_tb +CARTRIDGE_HEX=$(abspath $(IADTM_CONSOLE_DIR)/sw/huc6280_hucard_compat.hex)

verilator_sim_controller:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_ctrl --top-module tg16_controller_port_tb \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_controller_port.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_controller_port_tb.sv
	./obj_dir_tg16_ctrl/Vtg16_controller_port_tb

verilator_sim_vdc:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_vdc --top-module tg16_vdc_tb \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_vdc.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_vdc_tb.sv
	./obj_dir_tg16_vdc/Vtg16_vdc_tb

verilator_sim_vdc_timing_dma:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_vdc_g --top-module tg16_vdc_timing_dma_tb \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_vdc.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_vdc_timing_dma_tb.sv
	./obj_dir_tg16_vdc_g/Vtg16_vdc_timing_dma_tb

verilator_sim_bg_renderer:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_bg --top-module tg16_bg_renderer_tb \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_bg_renderer.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_bg_renderer_tb.sv
	./obj_dir_tg16_bg/Vtg16_bg_renderer_tb

verilator_sim_sprite_renderer:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_sprite --top-module tg16_sprite_renderer_tb \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_sprite_renderer.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_sprite_renderer_tb.sv
	./obj_dir_tg16_sprite/Vtg16_sprite_renderer_tb

verilator_sim_vce:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_vce --top-module tg16_vce_tb \
		$(TRUE_DUAL_PORT_MEMORY) $(IADTM_CONSOLE_DIR)/hdl/tg16_vce.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_vce_tb.sv
	./obj_dir_tg16_vce/Vtg16_vce_tb

verilator_sim_psg:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_psg --top-module tg16_psg_tb \
		$(HUC6280_HDL)/huc_6280_psg.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_psg_tb.sv
	./obj_dir_tg16_psg/Vtg16_psg_tb

verilator_sim_bus_control:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_bus --top-module tg16_bus_control_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_bus_control_tb.sv
	./obj_dir_tg16_bus/Vtg16_bus_control_tb

verilator_sim_video_bus:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_video_bus --top-module tg16_video_bus_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_video_bus_tb.sv
	./obj_dir_tg16_video_bus/Vtg16_video_bus_tb

verilator_sim_cpu_interrupts:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_irq --top-module huc_6280_gate8_tb \
		$(HUC6280_HDL)/huc_6280_regs.sv $(HUC6280_HDL)/huc_6280_inst.sv \
		$(HUC6280_HDL)/huc_6280_core.sv $(HUC6280_HDL)/../hvl/huc_6280_gate8_tb.sv
	./obj_dir_tg16_irq/Vhuc_6280_gate8_tb

verilator_sim_integrated_demo:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_demo --top-module tg16_integrated_demo_tb \
		$(HUC6280_HDL)/huc_6280_psg.sv \
		$(TRUE_DUAL_PORT_MEMORY) \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_controller_port.sv $(IADTM_CONSOLE_DIR)/hdl/tg16_vdc.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_bg_renderer.sv $(IADTM_CONSOLE_DIR)/hdl/tg16_sprite_renderer.sv $(IADTM_CONSOLE_DIR)/hdl/tg16_vce.sv \
		$(IADTM_CONSOLE_DIR)/hvl/tg16_integrated_demo_tb.sv
	./obj_dir_tg16_demo/Vtg16_integrated_demo_tb

verilator_sim_hucard_compat:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		-GCARTRIDGE_HEX=\"$(abspath $(IADTM_CONSOLE_DIR)/sw/huc6280_hucard_compat.hex)\" \
		--Mdir obj_dir_tg16_compat --top-module tg16_hucard_compat_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_hucard_compat_tb.sv
	./obj_dir_tg16_compat/Vtg16_hucard_compat_tb

test_tg16_rom_converter:
	python3 -m unittest $(IADTM_CONSOLE_DIR)/sw/tg16_tools/test_tg16_rom_to_hex.py

obj_dir_tg16_trace/Vtg16_trace_parity_tb:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing \
		--Mdir obj_dir_tg16_trace --top-module tg16_trace_parity_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_trace_parity_tb.sv

generate_tg16_trace: obj_dir_tg16_trace/Vtg16_trace_parity_tb
	./obj_dir_tg16_trace/Vtg16_trace_parity_tb +GENERATE_TRACE=1 \
		+TRACE_FILE=$(IADTM_CONSOLE_DIR)/hvl/reference/huc6280_system_smoke.trace

verilator_sim_trace_parity: obj_dir_tg16_trace/Vtg16_trace_parity_tb
	./obj_dir_tg16_trace/Vtg16_trace_parity_tb \
		+TRACE_FILE=$(IADTM_CONSOLE_DIR)/hvl/reference/huc6280_system_smoke.trace

verilator_sim_board_top:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv --timing -GROM_HEX=\"$(ROM_HEX)\" \
		--Mdir obj_dir_tg16_board --top-module tg16_fpga_top_tb \
		$(HUC6280_SOURCES) $(VGA_HDL)/vga_syn_counters.sv \
		$(MEMORY_HDL)/simple_dual_port_memory.sv $(TRUE_DUAL_PORT_MEMORY) $(IADTM_CONSOLE_DIR)/hdl/tg16_system.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_controller_port.sv $(IADTM_CONSOLE_DIR)/hdl/tg16_vdc.sv $(IADTM_CONSOLE_DIR)/hdl/tg16_vce.sv \
		$(IADTM_CONSOLE_DIR)/hdl/tg16_board_io.sv $(IADTM_CONSOLE_DIR)/hdl/tg16.sv $(IADTM_CONSOLE_DIR)/hvl/tg16_fpga_top_tb.sv
	./obj_dir_tg16_board/Vtg16_fpga_top_tb

verify_tg16_release:
	@echo "$(TG16_TRACE_SHA256)  $(IADTM_CONSOLE_DIR)/hvl/reference/huc6280_system_smoke.trace" | sha256sum -c -
	@test -s $(PROJECT_DIR)/$(PROJECT).sof || \
		{ echo "ERROR: missing $(PROJECT_DIR)/$(PROJECT).sof; run make bit"; exit 1; }
	@grep -q "Worst-case Slack[[:space:]]*; [[:space:]]*[0-9]" $(PROJECT_DIR)/$(PROJECT).sta.rpt || \
		{ echo "ERROR: TimeQuest setup slack is not positive"; exit 1; }
	@grep -q "Design is fully constrained for setup requirements" $(PROJECT_DIR)/$(PROJECT).sta.rpt
	@grep -q "Design is fully constrained for hold requirements" $(PROJECT_DIR)/$(PROJECT).sta.rpt

tg16_rom_hex:
	@if [ -z "$(TG16_ROM)" ]; then \
		echo "ERROR: set TG16_ROM=/path/to/hucard.pce to generate TG16_ROM_HEX"; \
		exit 1; \
	fi
	python3 $(TG16_ROM_CONVERTER) "$(TG16_ROM)" --output "$(TG16_ROM_HEX)" --manifest "$(TG16_ROM_MANIFEST)"

tg16_gate_a: verilator_sim verilator_lint_top

tg16_gate_b: tg16_gate_a verilator_sim_wram_mirror synth

tg16_gate_d: tg16_gate_b verilator_sim_clocking

tg16_gate_e: tg16_gate_d verilator_sim_controller

tg16_gate_f: tg16_gate_e verilator_sim_vdc

tg16_gate_g: tg16_gate_f verilator_sim_vdc_timing_dma

tg16_gate_h: tg16_gate_g verilator_sim_bg_renderer

tg16_gate_i: tg16_gate_h verilator_sim_sprite_renderer

tg16_gate_j: tg16_gate_i verilator_sim_vce

tg16_gate_k: tg16_gate_j verilator_sim_psg

tg16_gate_l: tg16_gate_k verilator_sim_cpu_interrupts verilator_sim_bus_control verilator_sim_video_bus synth

tg16_gate_m: tg16_gate_l verilator_sim_integrated_demo

tg16_gate_n: tg16_gate_m verilator_sim_hucard_compat verilator_sim_external_cart test_tg16_rom_converter

tg16_gate_o: tg16_gate_n verilator_sim_trace_parity

tg16_gate_p_preflight: tg16_gate_o verilator_sim_board_top bit verify_tg16_release

synth:
	$(QUARTUS)/quartus_map $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

fit:
	$(QUARTUS)/quartus_fit $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

asm:
	$(QUARTUS)/quartus_asm $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

sta:
	$(QUARTUS)/quartus_sta $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

bit: synth fit asm sta

clean:
	rm -rf obj_dir_tg16 obj_dir_tg16_clocking obj_dir_tg16_wram obj_dir_tg16_ctrl obj_dir_tg16_vdc obj_dir_tg16_vdc_g obj_dir_tg16_bg obj_dir_tg16_sprite obj_dir_tg16_vce obj_dir_tg16_psg obj_dir_tg16_bus obj_dir_tg16_video_bus obj_dir_tg16_irq obj_dir_tg16_demo obj_dir_tg16_compat obj_dir_tg16_external_cart obj_dir_tg16_trace obj_dir_tg16_board $(PROJECT_DIR)/db \
		$(PROJECT_DIR)/incremental_db \
		$(PROJECT_DIR)/output_files
