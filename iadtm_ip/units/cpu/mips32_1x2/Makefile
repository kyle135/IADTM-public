# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := cpu
UNIT_NAME  := mips32_1x2
TOP_NAME   := mips32_1x2
# mips32_1x2 is the multi-core wrapper; it instantiates mips32_1 cores plus
# ahb_arbiter / ahb_decoder / boot_rom_ahb. mips32_1 itself synthesizes on
# the slang frontend (the native verilog frontend chokes on its newer SV
# constructs); reuse that here too.
# Define SYNTHESIS so the `ifndef SYNTHESIS guard in boot_rom_ahb.sv suppresses
# $readmemh (unsupported by Yosys) during synthesis while simulation still works.
LIBRELANE_SLANG_OPTS := -D SYNTHESIS
LIBRELANE_CLOCK_PORT := cpu_clk
# The default strategy (AREA 0) does not finish on the FPU's logic, over 1,000 gates deep:
# abc was still in its fraig_restore step after 7.5 hours. \u0020 is a JSON space, as Make
# splits this list at spaces.
LIBRELANE_CONFIG_OVERRIDES ?= 'SYNTH_STRATEGY="AREA\u00203"'
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
# $(sort) alphabetises and would put ahb_arbiter_hvl_pkg before ahb_hvl_pkg
# (and mips32_1_hvl_pkg before its program_counter/instruction_decoder/etc.
# child packages) — wrong order for VCS, which parses files left-to-right and
# rejects forward package references. $(call uniq, ...) dedups while keeping
# the dependency order built up by the included filelists.
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(THIS_MAKEFILE_DIRECTORY)/hvl/mips32_1x2_tb.sv
C_FILES :=
TB_NAME := mips32_1x2_tb
clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
	-rm -rf obj_dir obj_dir_*

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp verilator_decoder_all verilator_data_arbiter_repro verilator_ll_sc_invalidation verilator_irq verilator_ddr verilator_boot_rom verilator_sysbus
# hw_irq delivery to both cores (VER-046): boot program hvl/mips32_1x2_irq_boot.S
# IRQ_CTRL = 1 too (the controller's reset masks: every line to both cores, the same checks)
verilator_irq:
	$(VERILATOR) --binary --sv --timing -j $(or $(VERILATOR_BUILD_JOBS),2) --top-module mips32_1x2_irq_tb -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_irq -o Vmips32_1x2_irq_tb $(VERILOG_HDL_FILES) hvl/mips32_1x2_irq_tb.sv
	./obj_dir_irq/Vmips32_1x2_irq_tb
	$(VERILATOR) --binary --sv --timing -j $(or $(VERILATOR_BUILD_JOBS),2) +define+IRQ_TB_CTRL=1 --top-module mips32_1x2_irq_tb -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_irq_ctrl -o Vmips32_1x2_irq_tb $(VERILOG_HDL_FILES) hvl/mips32_1x2_irq_tb.sv
	./obj_dir_irq_ctrl/Vmips32_1x2_irq_tb
# DDR through kseg0 and kseg1 (BUG-094): boot program hvl/mips32_1x2_ddr_boot.S
verilator_ddr:
	$(VERILATOR) --binary --sv --timing -j $(or $(VERILATOR_BUILD_JOBS),2) --top-module mips32_1x2_ddr_tb -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_ddr -o Vmips32_1x2_ddr_tb $(VERILOG_HDL_FILES) hvl/mips32_1x2_ddr_tb.sv
	./obj_dir_ddr/Vmips32_1x2_ddr_tb
# The boot ROM of the ASIC build (BUG-095): boot_rom_image regenerates its constants after a
# change to hdl/boot_rom.hex; verilator_boot_rom checks them.
boot_rom_image:
	python3 scripts/boot_rom_image.py hdl/boot_rom.hex hdl/boot_rom_image_pkg.sv
verilator_boot_rom:
	python3 scripts/boot_rom_image.py hdl/boot_rom.hex hdl/boot_rom_image_pkg.sv --check
	$(VERILATOR) --binary --sv --timing -DSYNTHESIS --top-module boot_rom_image_tb -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Mdir obj_dir_boot_rom $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv hdl/boot_rom_image_pkg.sv hdl/boot_rom_ahb.sv hvl/boot_rom_image_tb.sv
	./obj_dir_boot_rom/Vboot_rom_image_tb
# SYSTEM_BUS = 1 with a write-through D-cache, as the A-E4GX75 uses it: both cores run
# hvl/mips32_1x2_sysbus_boot.S on a system the bench decodes, with random wait states.
# SYSBUS_RUNS: seed:most-wait-states pairs. SYSBUS_IRQ: IRQ_CTRL values (1 adds the
# interrupt controller and the program's interrupt checks).
SYSBUS_LINES ?= 4 16
SYSBUS_IRQ   ?= 0 1
SYSBUS_RUNS  ?= 1:0 2:3 3:7
verilator_sysbus:
	@set -e; for n in $(SYSBUS_LINES); do for q in $(SYSBUS_IRQ); do \
	  o=obj_dir_sysbus_$${n}_$$q; \
	  $(VERILATOR) --binary --sv --timing -j $(or $(VERILATOR_BUILD_JOBS),2) +define+SYSBUS_LINES=$$n +define+SYSBUS_IRQ=$$q --top-module mips32_1x2_sysbus_tb -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $$o -o Vmips32_1x2_sysbus_tb $(VERILOG_HDL_FILES) hvl/mips32_1x2_sysbus_tb.sv > $$o.log 2>&1 || { cat $$o.log; exit 1; }; \
	  for r in $(SYSBUS_RUNS); do \
	    ./$$o/Vmips32_1x2_sysbus_tb +SEED=$${r%%:*} +WAITS=$${r##*:} > sysbus_check.log 2>&1 || { cat sysbus_check.log; exit 1; }; \
	    grep -E 'FAIL|passed|Error' sysbus_check.log; grep -q '\] PASS$$' sysbus_check.log; \
	  done; \
	done; done

# Rebuild hvl/mips32_1x2_sysbus_boot.hex from its source (GNU as for MIPS, as for the A-E4GX75 firmware)
MIPS_PREFIX ?= $(shell for p in mips-linux-gnu- mipsel-linux-gnu- mips64-linux-gnu- mips64el-linux-gnu- mips-elf-; do command -v $${p}as >/dev/null 2>&1 && { echo $$p; break; }; done)
sysbus_boot:
	mkdir -p obj_dir_sysbus_boot
	$(MIPS_PREFIX)gcc -EL -march=mips32 -mabi=32 -mno-abicalls -fno-pic -c -x assembler-with-cpp hvl/mips32_1x2_sysbus_boot.S -o obj_dir_sysbus_boot/boot.o
	$(MIPS_PREFIX)objcopy -O binary -j .text obj_dir_sysbus_boot/boot.o obj_dir_sysbus_boot/boot.bin
	python3 scripts/sysbus_boot_hex.py obj_dir_sysbus_boot/boot.o obj_dir_sysbus_boot/boot.bin $(MIPS_PREFIX)objdump hvl/mips32_1x2_sysbus_boot.hex

.PHONY: verilator_sysbus sysbus_boot

verilator_decoder_all: ; $(VERILATOR) --binary --timing --top-module ahb_decoder_tb -Wall -Wno-fatal -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM hdl/ahb_decoder.sv hvl/ahb_decoder_tb.sv -Mdir obj_dir_decoder && ./obj_dir_decoder/Vahb_decoder_tb
verilator_data_arbiter_repro: ; $(VERILATOR) --binary --timing --top-module data_arbiter_repro_tb -Wall -Wno-fatal -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM ../mips32_1/hdl/mips32_1_hdl_pkg.sv ../mips32_1/data_memory/hdl/data_memory.sv ../../ahb/ahb_arbiter/hdl/ahb_arbiter.sv hvl/data_arbiter_repro_tb.sv -Mdir obj_dir_data_arbiter_repro && ./obj_dir_data_arbiter_repro/Vdata_arbiter_repro_tb
verilator_ll_sc_invalidation: ; $(VERILATOR) --binary --timing --top-module ll_sc_invalidation_tb -Wall -Wno-fatal -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM ../mips32_1/hdl/mips32_1_hdl_pkg.sv ../mips32_1/data_memory/hdl/data_memory.sv hvl/ll_sc_invalidation_tb.sv -Mdir obj_dir_ll_sc_invalidation && ./obj_dir_ll_sc_invalidation/Vll_sc_invalidation_tb
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all verilator_compile_for_simulation verilator_decoder_all verilator_data_arbiter_repro verilator_ll_sc_invalidation verilator_irq verilator_ddr verilator_boot_rom boot_rom_image
