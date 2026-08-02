PROJECT := fpga_top
PROJECT_DIR := syn

THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_DIRECTORY := $(dir $(abspath $(THIS_MAKEFILE)))
IADTM_ROOT := $(abspath $(THIS_DIRECTORY)/../../..)
IADTM_FPGA := $(IADTM_ROOT)/iadtm_fpga
HUC6280_HDL := $(IADTM_ROOT)/iadtm_ip/units/cpu/huc_6280/hdl
VGA_HDL := $(IADTM_ROOT)/iadtm_ip/units/display/vga/hdl
MEMORY_HDL := $(IADTM_ROOT)/iadtm_ip/units/memory/simple_dual_port_memory/hdl

include $(IADTM_FPGA)/inc/tools.mk

QUARTUS ?= $(QUARTUS_BIN)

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
	verilator_sim_wram_mirror tg16_gate_a tg16_gate_b \
	synth fit asm sta bit clean

all: verilator_sim

verilator_lint:
	$(VERILATOR) --lint-only --Wall -Wno-fatal -sv \
		--top-module tg16_system_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		hdl/tg16_system.sv hvl/tg16_system_tb.sv

verilator_lint_top:
	$(VERILATOR) --lint-only --Wall -Wno-fatal -sv \
		--top-module tg16_fpga_top \
		$(HUC6280_SOURCES) $(VGA_HDL)/vga_syn_counters.sv \
		$(MEMORY_HDL)/simple_dual_port_memory.sv hdl/tg16_system.sv \
		hdl/tg16_fpga_top.sv

verilator_sim:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv \
		--Mdir obj_dir_tg16 --top-module tg16_system_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		hdl/tg16_system.sv hvl/tg16_system_tb.sv
	./obj_dir_tg16/Vtg16_system_tb

verilator_sim_wram_mirror:
	$(VERILATOR) --binary --Wall -Wno-fatal -sv \
		--Mdir obj_dir_tg16_wram --top-module tg16_wram_mirror_tb \
		$(HUC6280_SOURCES) $(MEMORY_HDL)/simple_dual_port_memory.sv \
		hdl/tg16_system.sv hvl/tg16_wram_mirror_tb.sv
	./obj_dir_tg16_wram/Vtg16_wram_mirror_tb

tg16_gate_a: verilator_sim verilator_lint_top

tg16_gate_b: tg16_gate_a verilator_sim_wram_mirror synth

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
	rm -rf obj_dir_tg16 obj_dir_tg16_wram $(PROJECT_DIR)/db \
		$(PROJECT_DIR)/incremental_db \
		$(PROJECT_DIR)/output_files