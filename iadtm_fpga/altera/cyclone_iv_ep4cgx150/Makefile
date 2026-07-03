PROJECT     := fpga_top
PROJECT_DIR := syn

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../inc/tools.mk)

QUARTUS     ?= $(QUARTUS_BIN)

QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_PGM := $(QUARTUS)/quartus_pgm
QUARTUS_EDA := $(QUARTUS)/quartus_eda

CABLE       ?= USB-Blaster [5-2]
SOF_CANDIDATES := $(PROJECT_DIR)/output_files/$(PROJECT).sof $(PROJECT_DIR)/$(PROJECT).sof
SOF_FILE    := $(firstword $(wildcard $(SOF_CANDIDATES)))
ifeq ($(SOF_FILE),)
SOF_FILE    := $(PROJECT_DIR)/output_files/$(PROJECT).sof
endif

PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf

.PHONY: all build synth fit asm sta bit program sim quartus_sim clean help

all: bit

build: bit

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

quartus_sim: bit
	$(QUARTUS_EDA) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT) \
	    --simulation --tool=modelsim --format=verilog

clean:
	rm -rf $(PROJECT_DIR)/db
	rm -rf $(PROJECT_DIR)/incremental_db
	rm -rf $(PROJECT_DIR)/output_files
	rm -f  $(PROJECT_DIR)/*.rpt
	rm -f  $(PROJECT_DIR)/*.smsg

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make synth  - run Analysis & Synthesis (quartus_map)' \
	  '  make fit    - run Fitter / place-and-route (quartus_fit)' \
	  '  make asm    - run Assembler / generate .sof (quartus_asm)' \
	  '  make sta    - run Static Timing Analysis (quartus_sta)' \
	  '  make bit    - full compile: synth -> fit -> asm -> sta' \
		  '  make sim    - generate Quartus simulation files for Questa/ModelSim' \
		  '  make quartus_sim - alias of sim' \
	  '  make clean  - remove Quartus-generated build artifacts' \
	  '' \
	  'Variables:' \
	  '  QUARTUS=/path/to/quartus/bin'
