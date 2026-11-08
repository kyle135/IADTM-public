SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := cpu
UNIT_NAME  := mips32_1x4
TOP_NAME   := mips32_1x4

# mips32_1x4 is the quad-core wrapper; it instantiates 4× mips32_1 cores plus
# ahb_4_to_1_arbiter + icache_4kb per core. Reuse slang frontend for consistency
# with mips32_1.
LIBRELANE_SLANG_OPTS := -D SYNTHESIS

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)

TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(THIS_MAKEFILE_DIRECTORY)/hvl/mips32_1x4_tb.sv
C_FILES :=
TB_NAME := mips32_1x4_tb

#----------------------------------------------------------------------------------------
# Clean target
#----------------------------------------------------------------------------------------
clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd *.vvp *.vcd.fst *.jou *.log *.pb *.wdb
	-rm -rf xsim.dir *.timestamp obj_dir obj_dir_*

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
verilator_lint: .verilator.lint.timestamp
sim: verilator_all

verilator_arbiter_phase_smoke:
	$(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module ahb_4_to_1_arbiter_tb --Mdir obj_dir_arbiter_phase -o sim \
	    hdl/ahb_4_to_1_arbiter.sv hvl/ahb_4_to_1_arbiter_tb.sv
	./obj_dir_arbiter_phase/sim

#----------------------------------------------------------------------------------------
# Boot ROM check (Verilator): hvl/boot_rom_ahb_tb.sv reads each image through
# boot_rom_ahb at the GX150 depth (4 K words) and at the module default (16 K words).
# The tracked fixture (600 distinct words) always runs; the stage-0 image, which the
# GX150 board's `make bootrom_sync` writes to hdl/boot_rom.hex (untracked), runs when
# it exists.
#----------------------------------------------------------------------------------------
BOOT_ROM_DEPTHS ?= 4096 16384
BOOT_ROM_IMAGES ?= $(MIPS32_1X4_HVL_DIRECTORY)/boot_rom_ahb_tb.hex \
                   $(wildcard $(MIPS32_1X4_HDL_DIRECTORY)/boot_rom.hex)

boot_rom_check:
	@rm -f boot_rom_check.log
	@set -e; for img in $(BOOT_ROM_IMAGES); do for d in $(BOOT_ROM_DEPTHS); do \
		obj=obj_dir_boot_rom_$$(basename $$img .hex)_$$d; \
		$(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
		    --top-module boot_rom_ahb_tb -GDEPTH_WORDS=$$d -GHEX_FILE="\"$$img\"" \
		    --Mdir $$obj -o sim \
		    $(MIPS32_1X4_HDL_DIRECTORY)/boot_rom_ahb.sv $(MIPS32_1X4_HVL_DIRECTORY)/boot_rom_ahb_tb.sv \
		    > $$obj.log 2>&1 || { cat $$obj.log; exit 1; }; \
		echo "[boot_rom_check] $$(basename $$img)"; \
		./$$obj/sim | tee -a boot_rom_check.log | grep -E '^\[boot_rom_ahb_tb\]|^\[FAIL\]'; \
	done; done
	@test "$$(grep -c 'RESULT: PASS' boot_rom_check.log)" -eq $$(( $(words $(BOOT_ROM_IMAGES)) * $(words $(BOOT_ROM_DEPTHS)) ))

icache_check:
	@rm -rf obj_dir_icache_4kb_tb
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module icache_4kb_tb --Mdir obj_dir_icache_4kb_tb -o sim \
	    $(MIPS32_1X4_HDL_DIRECTORY)/icache_4kb.sv $(MIPS32_1X4_HVL_DIRECTORY)/icache_4kb_tb.sv \
	    > obj_dir_icache_4kb_tb.log 2>&1 || { cat obj_dir_icache_4kb_tb.log; exit 1; }
	@./obj_dir_icache_4kb_tb/sim | tee icache_check.log | grep -E '^INFO|^----|^PASS|^FAIL'
	@grep -q '^PASS: icache_4kb_tb' icache_check.log

# D-cache (FEAT-015 step 4) against a reference model; each mutant must fail.
dcache_check:
	@rm -rf obj_dir_dcache_4kb_tb dcache_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module dcache_4kb_tb --Mdir obj_dir_dcache_4kb_tb -o sim \
	    $(MIPS32_1X4_HDL_DIRECTORY)/dcache_4kb.sv $(MIPS32_1X4_HVL_DIRECTORY)/dcache_4kb_tb.sv \
	    > obj_dir_dcache_4kb_tb.log 2>&1 || { cat obj_dir_dcache_4kb_tb.log; exit 1; }
	@./obj_dir_dcache_4kb_tb/sim | tee dcache_check.log | grep -E '^INFO|^----|^PASS|^FAIL'
	@grep -q '^PASS: dcache_4kb_tb' dcache_check.log
	@for mut in "+MUT_NO_MERGE" "+MUT_NO_DROP" "+MUT_NO_POISON"; do \
		echo "[dcache_check] mutant $$mut (must fail)"; \
		if ./obj_dir_dcache_4kb_tb/sim $$mut | tee -a dcache_check.log | grep -q '^PASS: dcache_4kb_tb'; then \
			echo "FAIL: mutant $$mut not caught"; exit 1; fi; \
	done
	@echo "PASS: dcache_check"

# D-cache behind real cores: cached and uncached copies of one program must agree.
dcache_core_check:
	@rm -rf obj_dir_dcache_core_tb dcache_core_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module dcache_core_tb $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_dcache_core_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/dcache_core_tb.sv \
	    > obj_dir_dcache_core_tb.log 2>&1 || { cat obj_dir_dcache_core_tb.log; exit 1; }
	@./obj_dir_dcache_core_tb/sim | tee dcache_core_check.log | grep -E '^INFO|^PASS|^FAIL'
	@grep -q '^PASS: dcache_core_tb' dcache_core_check.log
	@echo "[dcache_core_check] mutant +MUT_NO_MERGE (must fail)"
	@if ./obj_dir_dcache_core_tb/sim +MUT_NO_MERGE | tee -a dcache_core_check.log | grep -q '^PASS: dcache_core_tb'; then \
		echo "FAIL: mutant +MUT_NO_MERGE not caught"; exit 1; fi
	@echo "PASS: dcache_core_check"

icache_core_check:
	@rm -rf obj_dir_icache_core_tb
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module icache_core_tb $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_icache_core_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/icache_core_tb.sv \
	    > obj_dir_icache_core_tb.log 2>&1 || { cat obj_dir_icache_core_tb.log; exit 1; }
	@./obj_dir_icache_core_tb/sim | tee icache_core_check.log | grep -E '^INFO|^----|^PASS|^FAIL'
	@grep -q '^PASS: icache_core_tb' icache_core_check.log

# Self-modifying code (FEAT-015): SYNCI and CACHE must make a rewritten line run; with the
# I-cache invalidate tied off (mutant) the bench must fail.
icache_smc_check:
	@rm -rf obj_dir_icache_smc_tb icache_smc_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module icache_smc_tb $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_icache_smc_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/icache_smc_tb.sv \
	    > obj_dir_icache_smc_tb.log 2>&1 || { cat obj_dir_icache_smc_tb.log; exit 1; }
	@for run in "" "+CACHE_OP"; do \
		echo "[icache_smc_check] $${run:-SYNCI}"; \
		./obj_dir_icache_smc_tb/sim $$run | tee -a icache_smc_check.log | grep -E '^PASS|^FAIL'; \
	done
	@for mut in "+NO_INVALIDATE" "+CACHEABLE_ALL"; do \
		echo "[icache_smc_check] mutant $$mut (must fail)"; \
		if ./obj_dir_icache_smc_tb/sim $$mut | tee -a icache_smc_check.log | grep -q '^PASS: icache_smc_tb'; then \
			echo "FAIL: mutant $$mut not caught"; exit 1; fi; \
	done
	@test "$$(grep -c '^PASS: icache_smc_tb' icache_smc_check.log)" -eq 2
	@echo "PASS: icache_smc_check"

#----------------------------------------------------------------------------------------
# Interrupt control checks (Verilator). irq_ctrl_check runs mips32_1x4_irq_ctrl against a
# reference model; irq_check runs the four real cores through IPIs and external routing.
#----------------------------------------------------------------------------------------
IRQ_CHECK_WAITS ?= 0 3

irq_ctrl_check:
	@rm -rf obj_dir_irq_ctrl_tb
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module mips32_1x4_irq_ctrl_tb --Mdir obj_dir_irq_ctrl_tb -o sim \
	    $(MIPS32_1X4_HDL_DIRECTORY)/mips32_1x4_irq_ctrl.sv $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_irq_ctrl_tb.sv \
	    > obj_dir_irq_ctrl_tb.log 2>&1 || { cat obj_dir_irq_ctrl_tb.log; exit 1; }
	@./obj_dir_irq_ctrl_tb/sim | tee irq_ctrl_check.log | grep -E '^INFO|^----|^PASS|^FAIL'
	@grep -q '^PASS: mips32_1x4_irq_ctrl_tb' irq_ctrl_check.log

irq_check:
	@rm -rf obj_dir_irq_tb irq_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module mips32_1x4_irq_tb $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_irq_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_irq_tb.sv \
	    > obj_dir_irq_tb.log 2>&1 || { cat obj_dir_irq_tb.log; exit 1; }
	@for w in $(IRQ_CHECK_WAITS); do \
		./obj_dir_irq_tb/sim +WAITS=$$w | tee -a irq_check.log | grep -E '^INFO|^----|^PASS|^FAIL'; \
	done
	@test "$$(grep -c '^PASS: mips32_1x4_irq_tb' irq_check.log)" -eq $(words $(IRQ_CHECK_WAITS))

#----------------------------------------------------------------------------------------
# Help target
#----------------------------------------------------------------------------------------
help:
	@echo "mips32_1x4 Makefile targets:"
	@echo "  clean           - Remove generated files"
	@echo "  sim             - Run simulation (VCS/Verilator)"
	@echo "  boot_rom_check  - Check boot_rom_ahb against a reference model (Verilator)"
	@echo "  icache_check    - Check icache_4kb against a reference model (Verilator)"
	@echo "  icache_core_check - Run a mips32_1 core through icache_4kb (Verilator)"
	@echo "  icache_smc_check  - SYNCI/CACHE invalidate the I-cache on self-modifying code (Verilator)"
	@echo "  irq_ctrl_check  - Check mips32_1x4_irq_ctrl against a reference model (Verilator)"
	@echo "  irq_check       - Run four cores through IPIs and external interrupts (Verilator)"
	@echo "  librelane_synth - Synthesize with LibreLane"
	@echo "  librelane       - Run the full LibreLane ASIC flow"
	@echo "  verilator_lint  - Run Verilator linting"
	@echo "  help            - Show this help message"

.PHONY: clean sim verilator_compile_for_simulation verilator_all verilator_lint boot_rom_check icache_check icache_core_check icache_smc_check irq_ctrl_check irq_check verilator_arbiter_phase_smoke help
