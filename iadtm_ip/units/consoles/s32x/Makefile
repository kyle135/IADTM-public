#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  Sega 32X (README.md): the benches and the fit trial.
#
#   make verilator_all     Assemble the test cartridges, build and run every bench
#   make questa_all        The same with Questa
#   make boot_rom          Build sw/boot into hdl/s32x_boot_rom.svh again (needs sh-elf)
#   make boot_rom_check    Is that file what sw/boot builds?
#   make s32x_fit          The Mega Drive's board core with s32x in md's place,
#                          placed and routed out of context on the XC7Z020
#                          (syn/s32x_fit.sv)
#   make s32x_fit_md       The same flow with md_zed_core alone: the baseline
#   make s32x_fit_lint     Verilator lint of the trial
#
# XILINX_IMPL_EXPLORE=1 takes the harder directives (iadtm_ip/tools/run_xilinx_impl.tcl).
#------------------------------------------------------------------------------
SHELL          := /bin/bash
S32X_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IP_ROOT        := $(abspath $(S32X_DIRECTORY)/../../..)
ZED_ROOT       := $(abspath $(IP_ROOT)/../iadtm_fpga/xilinx/zedboard_xc7z020)
MD_ZED         := $(ZED_ROOT)/md

IP_NAME   := consoles
UNIT_NAME := s32x
TOP_NAME  := s32x_md_map
VERILATOR_USE_UVM := 0

include $(IP_ROOT)/inc/tools.mk
include $(S32X_DIRECTORY)/inc/s32x_filelist.mk
.DEFAULT_GOAL := help

TOPS := $(S32X_TOPS)
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE) $(S32X_DIRECTORY)/hdl $(S32X_DIRECTORY)/hvl)
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES) $(S32X_HDL))
VERILOG_HVL_FILES := $(S32X_HVL)

# Test cartridges: sw/<name>.s with mot_68000's vasm, into $readmemh words; their Z80
# programs with the Mega Drive's assembler.
PYTHON    ?= python3
S32X_VASM ?= $(MOT_68000_DIRECTORY)/sw/bin/vasm
S32X_SW   := sw/out/s32x_gate1.hex sw/out/s32x_gate2.hex sw/out/s32x_gate3.hex sw/out/s32x_gate4.hex sw/out/s32x_gate5.hex

sw/out/%_z80.bin: sw/%_z80.asm
	@mkdir -p sw/out
	$(PYTHON) $(MD_DIRECTORY)/sw/z80asm.py $< $@ sw/out/$*_z80.lst
sw/out/s32x_gate1.hex: sw/out/s32x_gate1_z80.bin
sw/out/s32x_gate2.hex: sw/out/s32x_gate2_sh2.bin
sw/out/s32x_gate3.hex: sw/out/s32x_gate3_sh2.bin sw/out/s32x_gate1_z80.bin
sw/out/s32x_gate4.hex: sw/out/s32x_gate4_sh2.bin
sw/out/s32x_gate5.hex: sw/out/s32x_gate5_sh2.bin
sw/out/%.hex: sw/%.s $(S32X_VASM)
	@mkdir -p sw/out
	$(S32X_VASM) -Fbin -m68000 -no-opt -quiet -L sw/out/$*.lst -o sw/out/$*.bin $<
	$(PYTHON) $(MOT_68000_DIRECTORY)/sw/mkhex.py sw/out/$*.bin $@

# Our SH-2 boot ROMs. The generated file is committed, so a build needs no toolchain.
SH_CROSS ?= /NAS/tools/sh-elf/bin/sh-elf-
SH_FLAGS := -m2 -mb -nostdlib -Wl,-e,_start -Wl,--no-warn-rwx-segments
.PRECIOUS: sw/out/%.bin
sw/out/s32x_boot_%.bin: sw/boot/s32x_boot_%.S sw/boot/s32x_boot.inc
	@mkdir -p sw/out
	$(SH_CROSS)gcc $(SH_FLAGS) -Wl,-Ttext=0 -o sw/out/s32x_boot_$*.elf $<
	$(SH_CROSS)objcopy -O binary -j .text sw/out/s32x_boot_$*.elf $@
sw/out/s32x_boot_rom.svh: sw/boot/mk_boot_rom.py sw/out/s32x_boot_m.bin sw/out/s32x_boot_s.bin
	$(PYTHON) $^ $@
sw/out/s32x_%_sh2.bin: sw/s32x_%_crt0.S sw/s32x_%_sh2.c sw/s32x_%_sh2.ld
	@mkdir -p sw/out
	$(SH_CROSS)gcc -m2 -mb -O2 -Wall -Wextra -ffreestanding -nostdlib -Wl,-e,_m_start \
	    -Wl,--no-warn-rwx-segments -T sw/s32x_$*_sh2.ld -o sw/out/s32x_$*_sh2.elf $(filter-out %.ld,$^) -lgcc
	$(SH_CROSS)objcopy -O binary sw/out/s32x_$*_sh2.elf $@
boot_rom: sw/out/s32x_boot_rom.svh
	cp $< hdl/s32x_boot_rom.svh
boot_rom_check: sw/out/s32x_boot_rom.svh
	cmp $< hdl/s32x_boot_rom.svh && echo "boot_rom_check: PASS"

.verilator.compile.timestamp .questa.comp_sv.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) \
	$(S32X_DIRECTORY)/hvl/s32x_map_ref.svh
.verilator.simulate.timestamp .questa.simulate.timestamp: $(S32X_SW)
verilator_all: .verilator.simulate.timestamp
questa_all: .questa.simulate.timestamp

FIT_PART  := xc7z020clg484-1
FIT_TAG   ?=

.PHONY: help verilator_all questa_all boot_rom boot_rom_check s32x_fit s32x_fit_md s32x_fit_lint clean

help:
	@sed -n '/^#   make/,/^#---/p' $(S32X_DIRECTORY)/Makefile | grep -v '^#--' | sed 's/^# *//'

# $(1) run directory, $(2) constraint files, $(3) sources, $(4) extra defines
define fit_run
	@test -x "$(XILINX_SYNTH_VIVADO)" || { echo "$@: Vivado not found" >&2; exit 1; }
	mkdir -p $(1)
	printf '%s\n' $(3) > $(1)/sources.f
	printf '%s\n' $(ALL_VERILOG_INCLUDE) $(S32X_DIRECTORY)/hdl > $(1)/includes.f
	cat $(2) > $(1)/s32x_fit.xdc
	cd $(1) && XILINX_IMPL_OOC=1 $(XILINX_SYNTH_VIVADO) -mode batch -nojournal -notrace \
	    -log s32x_fit.log -source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
	    -tclargs s32x_fit $(FIT_PART) sources.f includes.f s32x_fit.xdc XILINX_VIVADO $(4) > run.out
	@grep -E "^\| (Slice LUTs|Slice Registers|Slice  |DSPs|Block RAM Tile)" $(1)/s32x_fit_utilization.rpt
	@cat $(1)/s32x_fit_impl_summary.txt
endef

$(FIT_CORE): $(MD_ZED)/hdl/md_zed_core.sv
	mkdir -p $(dir $@)
	sed 's/^    md u_md (/    s32x_fit_console u_md (/' $< > $@
	grep -q 's32x_fit_console u_md (' $@

s32x_fit: $(FIT_CORE)
	$(call fit_run,obj_s32x_fit$(FIT_TAG),syn/s32x_fit.xdc syn/s32x_fit_sh2.xdc,$(FIT_HDL),)

s32x_fit_md:
	$(call fit_run,obj_s32x_fit_md$(FIT_TAG),syn/s32x_fit.xdc,$(FIT_MD_HDL),MD_ONLY)

s32x_fit_lint: $(FIT_CORE)
	mkdir -p obj_s32x_fit_lint
	printf 'module BUFG (input wire I, output wire O); assign O = I; endmodule\n' > obj_s32x_fit_lint/bufg_stub.v
	$(VERILATOR) --lint-only --sv --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	    --top-module s32x_fit $(addprefix -I,$(ALL_VERILOG_INCLUDE) $(S32X_DIRECTORY)/hdl) obj_s32x_fit_lint/bufg_stub.v $(FIT_HDL)

clean:
	rm -rf obj_s32x_fit* obj_dir* sw/out consoles_s32x_work
	rm -f .*.timestamp .questa_*.f modelsim.ini transcript *_verilator_*.log consoles_*_vsim.log
