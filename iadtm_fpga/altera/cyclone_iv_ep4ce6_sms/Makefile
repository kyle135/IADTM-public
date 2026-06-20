PROJECT     := fpga_top
PROJECT_DIR := syn
QUARTUS     ?= /NAS/tools/altera/18.0/quartus/bin
VERILATOR_BIN ?= verilator
VERILATOR   := env CXX=clang++ LINK=clang++ CXXFLAGS=-std=c++20 $(VERILATOR_BIN) --compiler clang -MAKEFLAGS 'CXX=clang++ LINK=clang++ CXXFLAGS=-std=c++20'

QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_PGM := $(QUARTUS)/quartus_pgm

CABLE       ?= USB-Blaster [5-2]
SOF_FILE    := $(PROJECT_DIR)/output_files/$(PROJECT).sof
PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf

.PHONY: all synth fit asm sta bit program clean help \
	verilator_lint_map verilator_sim_map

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
	  '  make clean              - remove Quartus and Verilator artifacts'
