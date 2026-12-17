# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# NES console unit — standalone lint/build/sim flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := consoles
UNIT_NAME := nes
TOP_NAME  := nes
FPGA_SYNTH_TOP := nes_2c02_reference nes_joypad nes_mapper1 nes_mapper3 nes_mapper4 \
    nes_mapper7 nes_ppu_regs nes_vga_bg_test
VERILATOR_USE_UVM := 0

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/nes_filelist.mk)

TOPS := $(sort $(NES_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

.PHONY: help sim nes_mapper4_check nes_mapper4_core_check nes_mapper4_chr_check nes_mapper5_check verilator_compile_for_simulation verilator_all clean

help:
	@echo "Targets:"
	@echo "  sim / verilator_all  - Compile + run the self-contained testbenches"
	@echo "                         ($(NES_TOPS))"
	@echo "  clean                - Remove generated build artifacts"
	@echo "  nes_mapper4_check   - Fresh MMC3 mapper + renderer regression (native Linux)"
	@echo "  nes_mapper5_check   - MMC5 mapper (CPU side) directed regression"
	@echo ""
	@echo "NOT covered here: nes_apu/nes_dmc_dma/nes_interrupt/nes_oam_dma/nes_fpga_rom."
	@echo "Their DUT reaches nes_cart.sv, which needs a generated hdl/nes_cart_data.svh"
	@echo "+ nes_prg_data.hex (make nes_rom from a board target first produces these)."
	@echo "Run those (and any Quartus/ISE board build) from a board target, e.g.:"
	@echo "  cd ../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes && make help"

sim: verilator_all

nes_mapper4_check: nes_mapper4_core_check nes_mapper4_chr_check

nes_mapper4_core_check:
	@echo "[MMC3] Fresh focused register, PRG-window, CHR-register, and IRQ regression"
	@rm -rf obj_dir_nes_mapper4_check
	$(VERILATOR) --binary --Wall -Wno-fatal -sv $(VERILATOR_TIMING) \
		-I$(NES_HDL_DIRECTORY) \
		--top-module nes_mapper4_tb \
		--Mdir obj_dir_nes_mapper4_check \
		-o Vnes_mapper4_tb \
		$(NES_HDL_DIRECTORY)/nes_mapper4.sv \
		$(NES_HDL_DIRECTORY)/nes_prg_banks.sv \
		$(NES_HVL_DIRECTORY)/nes_mapper4_tb.sv
	./obj_dir_nes_mapper4_check/Vnes_mapper4_tb

nes_mapper4_chr_check:
	@echo "[MMC3] Fresh focused six-register renderer CHR-map regression"
	@rm -rf obj_dir_nes_mapper4_chr_check
	$(VERILATOR) --binary --Wall -Wno-fatal -sv $(VERILATOR_TIMING) \
		-I$(NES_HDL_DIRECTORY) \
		--top-module nes_mapper4_chr_tb \
		--Mdir obj_dir_nes_mapper4_chr_check \
		-o Vnes_mapper4_chr_tb \
		$(NES_HDL_DIRECTORY)/nes_vga_bg_test.sv \
		$(NES_HVL_DIRECTORY)/nes_mapper4_chr_tb.sv
	./obj_dir_nes_mapper4_chr_check/Vnes_mapper4_chr_tb

# MMC5: PRG modes, PRG RAM, multiplier, scanline IRQ, ExRAM gating and the state bus.
# Built with NES_EXTERNAL_PRG: the bench's PRG model returns each address's bank.
nes_mapper5_check:
	@echo "[MMC5] Focused PRG, RAM, multiplier, IRQ, ExRAM and state-bus regression"
	@rm -rf obj_dir_nes_mapper5_check
	$(VERILATOR) --binary --Wall -Wno-fatal -sv $(VERILATOR_TIMING) -DNES_EXTERNAL_PRG \
		-I$(NES_HDL_DIRECTORY) \
		--top-module nes_mapper5_tb \
		--Mdir obj_dir_nes_mapper5_check \
		-o Vnes_mapper5_tb \
		$(NES_HDL_DIRECTORY)/nes_mapper5.sv \
		$(NES_HDL_DIRECTORY)/nes_prg_banks.sv \
		$(NES_HVL_DIRECTORY)/nes_mapper5_tb.sv
	./obj_dir_nes_mapper5_check/Vnes_mapper5_tb

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -f *_verilator_lint.log
	-rm -rf obj_dir obj_dir_*
	-rm -f *.vcd
