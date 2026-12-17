# Author: Kyle D. Gilsdorf
SHELL       := /bin/bash
PROJECT     := fpga_top
PROJECT_DIR := syn

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
BOARD_DIRECTORY         := $(abspath $(THIS_MAKEFILE_DIRECTORY))
IADTM_ROOT              := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IADTM_IP_DIRECTORY      := $(abspath $(IADTM_ROOT)/iadtm_ip)
IADTM_FPGA_DIRECTORY    := $(abspath $(IADTM_ROOT)/iadtm_fpga)

VERILATOR_USE_UVM       := 0

include $(abspath $(IADTM_FPGA_DIRECTORY)/inc/tools.mk)

QUARTUS     ?= $(QUARTUS_BIN)

verilator_pkg_first = $(filter %_pkg.sv,$(1)) $(filter-out %_pkg.sv,$(1))

FPGA_VERILATOR_SRCS := $(shell find \
	$(BOARD_DIRECTORY)/hdl \
	$(IADTM_IP_DIRECTORY)/units/ahb \
	$(IADTM_IP_DIRECTORY)/units/apb \
	$(IADTM_IP_DIRECTORY)/units/axim \
	$(IADTM_IP_DIRECTORY)/units/basic_combinational_logic \
	$(IADTM_IP_DIRECTORY)/units/cpu/mos_6502 \
	$(IADTM_IP_DIRECTORY)/units/display \
	$(IADTM_IP_DIRECTORY)/units/math \
	$(IADTM_IP_DIRECTORY)/units/peripheral \
	$(IADTM_IP_DIRECTORY)/units/memory \
	-type f -path '*/hdl/*.sv' | sort; \
	echo $(BOARD_DIRECTORY)/hvl/fpga_top_tb.sv)
FPGA_VERILATOR_HDL_SRCS := $(filter-out %/hvl/%,$(FPGA_VERILATOR_SRCS))
FPGA_VERILATOR_HVL_SRCS := $(filter %/hvl/%,$(FPGA_VERILATOR_SRCS))

TOPS              := top
VERILOG_HDL_FILES := $(call verilator_pkg_first,$(FPGA_VERILATOR_HDL_SRCS))
VERILOG_HVL_FILES := $(call verilator_pkg_first,$(FPGA_VERILATOR_HVL_SRCS))
VERILOG_INCLUDE   := $(sort $(dir $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)))

VERILATOR_CXX      ?= $(if $(shell command -v clang++ 2>/dev/null),clang++,g++)
VERILATOR_COMPILER := $(if $(findstring clang,$(VERILATOR_CXX)),clang,gcc)

VERILATOR_BIN     := $(VERILATOR)
VERILATOR         := env CXX=$(VERILATOR_CXX) LINK=$(VERILATOR_CXX) CXXFLAGS=-std=c++20 $(VERILATOR_BIN) --compiler $(VERILATOR_COMPILER) -MAKEFLAGS 'CXX=$(VERILATOR_CXX) LINK=$(VERILATOR_CXX) CXXFLAGS=-std=c++20'
VERILATOR_CFLAGS  := -std=c++20
VERILATOR_UVM_INC :=
VERILATOR_UVM_PKG :=

QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_PGM := $(QUARTUS)/quartus_pgm
QUARTUS_EDA := $(QUARTUS)/quartus_eda

CABLE       ?= USB-Blaster [5-2]
SOF_FILE    := $(PROJECT_DIR)/$(PROJECT).sof

PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf

.PHONY: vga_test vga_test_program all build synth fit asm sta bit program sim quartus_sim clean help \
	quartus_all quartus_smoke \
	verilator_lint verilator_compile verilator_sim verilator_vcd verilator_all verilator_smoke

all: quartus_all

build: quartus_all

quartus_all: bit

quartus_smoke: synth fit asm sta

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

# On-board VGA bring-up image (test/vga_colour_bars): 640x480 colour bars on the board's
# own DE-15. Volatile: power-cycling restores the flash image.
VGA_TEST_DIR := test/vga_colour_bars
VGA_TEST_SOF := $(VGA_TEST_DIR)/output_files/rzrd_vga_colour_bars.sof

vga_test: $(VGA_TEST_SOF)

$(VGA_TEST_SOF): $(VGA_TEST_DIR)/rzrd_vga_colour_bars.sv $(VGA_TEST_DIR)/rzrd_vga_colour_bars.qsf \
                 $(VGA_TEST_DIR)/rzrd_vga_colour_bars.sdc \
                 $(IADTM_IP_DIRECTORY)/units/display/vga/hdl/vga_syn_counters.sv
	cd $(VGA_TEST_DIR) && $(QUARTUS)/quartus_sh --flow compile rzrd_vga_colour_bars > compile.log

vga_test_program: $(VGA_TEST_SOF)
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG --operation="p;$(VGA_TEST_SOF)"

sim: quartus_sim

quartus_sim: bit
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

clean:
	rm -rf $(PROJECT_DIR)/db
	rm -rf $(PROJECT_DIR)/incremental_db
	rm -rf $(PROJECT_DIR)/output_files
	rm -f  $(PROJECT_DIR)/*.rpt
	rm -f  $(PROJECT_DIR)/*.smsg
	rm -f  $(PROJECT_DIR)/*.summary
	rm -f  $(PROJECT_DIR)/*.sof $(PROJECT_DIR)/*.jdi $(PROJECT_DIR)/*.pin $(PROJECT_DIR)/*.sld
	rm -f  *.log *.timestamp .*.timestamp
	rm -rf obj_dir obj_dir_*
	rm -f  V*_tb V*_tb.exe
	rm -rf $(VGA_TEST_DIR)/db $(VGA_TEST_DIR)/incremental_db $(VGA_TEST_DIR)/output_files $(VGA_TEST_DIR)/compile.log

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make quartus_all      - run the full Quartus compile pipeline' \
	  '  make quartus_smoke    - run Quartus synth -> fit -> asm -> sta' \
	  '  make synth            - run Analysis & Synthesis (quartus_map)' \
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
	  '  make vga_test         - build the on-board VGA colour-bar test image' \
	  '  make vga_test_program - load it over JTAG (CABLE=...)' \
	  '  make clean            - remove Quartus and Verilator artifacts' \
	  '' \
	  'Variables:' \
	  '  QUARTUS=/path/to/quartus/bin'
