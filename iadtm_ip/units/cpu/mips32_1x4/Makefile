# Author: Kyle D. Gilsdorf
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
# PIPES = 1 runs the checks below on cores and caches with MULTIPLY_PIPE, ADDRESS_PIPE,
# TLB_WRITE_PIPE, FP_COMPARE_PIPE, FAST_ADD and HIT_PIPE on, as asic_top builds them. Some benches build the wrapper and some a core and its
# caches, and most leave the parameters alone, so it is copies of the RTL whose defaults are 1.
PIPES ?= 0
ifeq ($(PIPES),1)
PIPES_SRC := $(filter %/hdl/mips32_1x4.sv %/hdl/mips32_1.sv %/hdl/icache_4kb.sv %/hdl/dcache_4kb.sv,$(VERILOG_HDL_FILES))
$(shell mkdir -p obj_dir_pipes; for f in $(PIPES_SRC); do \
    sed -E 's/^( *parameter bit +[A-Z_]*_(PIPE|ADD) *= 1.b)0/\11/' $$f > obj_dir_pipes/$$(basename $$f); done)
ifneq ($(shell cat obj_dir_pipes/*.sv | grep -cE "^ *parameter bit +[A-Z_]*_(PIPE|ADD) *= 1.b1"),13)
$(error PIPES = 1 expects thirteen *_PIPE and *_ADD parameters: seven in mips32_1x4, four in mips32_1, one in each cache)
endif
VERILOG_HDL_FILES := $(foreach f,$(VERILOG_HDL_FILES),$(if $(filter $(f),$(PIPES_SRC)),obj_dir_pipes/$(notdir $(f)),$(f)))
endif
WRAPPER_FILE := $(filter %/mips32_1x4.sv,$(VERILOG_HDL_FILES))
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

# ahb_n_to_1_arbiter (data bus, HW-017): cycle-equivalent to ahb_4_to_1_arbiter at four
# masters, and five legal masters (the cores plus the debug master) all served correctly
arbiter_n_check:
	@rm -rf obj_dir_arbiter_n arbiter_n_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module ahb_n_to_1_arbiter_tb --Mdir obj_dir_arbiter_n -o sim \
	    $(MIPS32_1X4_HDL_DIRECTORY)/ahb_4_to_1_arbiter.sv $(MIPS32_1X4_HDL_DIRECTORY)/ahb_n_to_1_arbiter.sv \
	    $(MIPS32_1X4_HVL_DIRECTORY)/ahb_n_to_1_arbiter_tb.sv \
	    > obj_dir_arbiter_n.log 2>&1 || { cat obj_dir_arbiter_n.log; exit 1; }
	@./obj_dir_arbiter_n/sim | tee arbiter_n_check.log | grep -E '^INFO|^PASS|^FAIL'
	@grep -q '^PASS: ahb_n_to_1_arbiter_tb' arbiter_n_check.log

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
	    --top-module icache_4kb_tb -GHIT_PIPE=$(PIPES) --Mdir obj_dir_icache_4kb_tb -o sim \
	    $(MIPS32_1X4_HDL_DIRECTORY)/icache_4kb.sv $(MIPS32_1X4_HVL_DIRECTORY)/icache_4kb_tb.sv \
	    > obj_dir_icache_4kb_tb.log 2>&1 || { cat obj_dir_icache_4kb_tb.log; exit 1; }
	@./obj_dir_icache_4kb_tb/sim | tee icache_check.log | grep -E '^INFO|^----|^PASS|^FAIL'
	@grep -q '^PASS: icache_4kb_tb' icache_check.log
	@echo "[icache_check] mutant +MUT_NO_SNOOP (must fail)"
	@if ./obj_dir_icache_4kb_tb/sim +MUT_NO_SNOOP 2>&1 | tee -a icache_check.log | grep -q '^PASS: icache_4kb_tb'; then \
		echo "FAIL: mutant +MUT_NO_SNOOP not caught"; exit 1; fi
	@echo "[icache_check] mutant +MUT_LINE_NO_VALID (must fail)"
	@if ./obj_dir_icache_4kb_tb/sim +MUT_LINE_NO_VALID 2>&1 | tee -a icache_check.log | grep -q '^PASS: icache_4kb_tb'; then \
		echo "FAIL: mutant +MUT_LINE_NO_VALID not caught"; exit 1; fi
	@# Source mutant: a snoop of the line being filled does not poison it. (A Verilator
	@# force on snp_fill_c also silences snp_c, so the mutation is made in a copy.)
	@echo "[icache_check] mutant: snoop does not poison a fill (must fail)"
	@mkdir -p obj_dir_icache_4kb_mut && sed 's/^\(    wire snp_fill_c *= \).*;/\11'"'"'b0;/' $(MIPS32_1X4_HDL_DIRECTORY)/icache_4kb.sv > obj_dir_icache_4kb_mut/icache_4kb.sv
	@grep -q "wire snp_fill_c *= 1'b0;" obj_dir_icache_4kb_mut/icache_4kb.sv
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module icache_4kb_tb -GHIT_PIPE=$(PIPES) --Mdir obj_dir_icache_4kb_mut -o sim \
	    obj_dir_icache_4kb_mut/icache_4kb.sv $(MIPS32_1X4_HVL_DIRECTORY)/icache_4kb_tb.sv \
	    > obj_dir_icache_4kb_mut.log 2>&1 || { cat obj_dir_icache_4kb_mut.log; exit 1; }
	@if ./obj_dir_icache_4kb_mut/sim 2>&1 | tee -a icache_check.log | grep -q '^PASS: icache_4kb_tb'; then \
		echo "FAIL: snoop-poison mutant not caught"; exit 1; fi
	@echo "PASS: icache_check"

# D-cache (FEAT-015 step 4) against a reference model; each mutant must fail.
dcache_check:
	@rm -rf obj_dir_dcache_4kb_tb dcache_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module dcache_4kb_tb -GHIT_PIPE=$(PIPES) --Mdir obj_dir_dcache_4kb_tb -o sim \
	    $(MIPS32_1X4_HDL_DIRECTORY)/dcache_4kb.sv $(MIPS32_1X4_HVL_DIRECTORY)/dcache_4kb_tb.sv \
	    > obj_dir_dcache_4kb_tb.log 2>&1 || { cat obj_dir_dcache_4kb_tb.log; exit 1; }
	@./obj_dir_dcache_4kb_tb/sim | tee dcache_check.log | grep -E '^INFO|^----|^PASS|^FAIL'
	@grep -q '^PASS: dcache_4kb_tb' dcache_check.log
	@for mut in "+MUT_NO_MERGE" "+MUT_NO_DROP" "+MUT_NO_POISON" "+MUT_NO_SNOOP"; do \
		echo "[dcache_check] mutant $$mut (must fail)"; \
		if ./obj_dir_dcache_4kb_tb/sim $$mut | tee -a dcache_check.log | grep -q '^PASS: dcache_4kb_tb'; then \
			echo "FAIL: mutant $$mut not caught"; exit 1; fi; \
	done
	@# Source mutant: a snoop of the line being filled does not poison it. (A Verilator
	@# force on snp_fill_c also silences snp_c, so the mutation is made in a copy.)
	@echo "[dcache_check] mutant: snoop does not poison a fill (must fail)"
	@mkdir -p obj_dir_dcache_4kb_mut && sed 's/^\(    wire  *snp_fill_c *= \).*;/\11'"'"'b0;/' $(MIPS32_1X4_HDL_DIRECTORY)/dcache_4kb.sv > obj_dir_dcache_4kb_mut/dcache_4kb.sv
	@grep -q "wire  *snp_fill_c *= 1'b0;" obj_dir_dcache_4kb_mut/dcache_4kb.sv
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module dcache_4kb_tb -GHIT_PIPE=$(PIPES) --Mdir obj_dir_dcache_4kb_mut -o sim \
	    obj_dir_dcache_4kb_mut/dcache_4kb.sv $(MIPS32_1X4_HVL_DIRECTORY)/dcache_4kb_tb.sv \
	    > obj_dir_dcache_4kb_mut.log 2>&1 || { cat obj_dir_dcache_4kb_mut.log; exit 1; }
	@if ./obj_dir_dcache_4kb_mut/sim | tee -a dcache_check.log | grep -q '^PASS: dcache_4kb_tb'; then \
		echo "FAIL: snoop-poison mutant not caught"; exit 1; fi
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
# reference model, once for any external port (0) and once with IDLE_READY and a port that is
# ready when idle (1); irq_check runs the four real cores through IPIs and external routing.
#----------------------------------------------------------------------------------------
IRQ_CHECK_WAITS ?= 0 3

irq_ctrl_check: irq_ctrl_check_0 irq_ctrl_check_1

irq_ctrl_check_0 irq_ctrl_check_1: irq_ctrl_check_%:
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing --assert -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module mips32_1x4_irq_ctrl_tb --Mdir obj_dir_irq_ctrl_tb_$* -o sim -GIDLE_READY=$* \
	    $(MIPS32_1X4_HDL_DIRECTORY)/mips32_1x4_irq_ctrl.sv $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_irq_ctrl_tb.sv \
	    > obj_dir_irq_ctrl_tb_$*.log 2>&1 || { cat obj_dir_irq_ctrl_tb_$*.log; exit 1; }
	@./obj_dir_irq_ctrl_tb_$*/sim > irq_ctrl_check_$*.log 2>&1 || { cat irq_ctrl_check_$*.log; exit 1; }
	@grep -E '^INFO|^----|^PASS|^FAIL' irq_ctrl_check_$*.log
	@grep -q '^PASS: mips32_1x4_irq_ctrl_tb' irq_ctrl_check_$*.log

# Cache coherency across four cores with D-caches on (FEAT-015 step 5); each mutant must fail.
COH_CHECK_WAITS ?= 0 3

coh_check:
	@rm -rf obj_dir_coh_tb coh_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module mips32_1x4_coh_tb -I$(MIPS32_1X4_HVL_DIRECTORY) $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_coh_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_coh_tb.sv \
	    > obj_dir_coh_tb.log 2>&1 || { cat obj_dir_coh_tb.log; exit 1; }
	@for w in $(COH_CHECK_WAITS); do \
		./obj_dir_coh_tb/sim +WAITS=$$w | tee -a coh_check.log | grep -E '^INFO|^----|^PASS|^FAIL'; \
	done
	@test "$$(grep -c '^PASS: mips32_1x4_coh_tb' coh_check.log)" -eq $(words $(COH_CHECK_WAITS))
	@for mut in "+MUT_NO_DSNOOP" "+MUT_NO_ISNOOP"; do \
		echo "[coh_check] mutant $$mut (must fail)"; \
		if ./obj_dir_coh_tb/sim $$mut | tee -a coh_check.log | grep -q '^PASS: mips32_1x4_coh_tb'; then \
			echo "FAIL: mutant $$mut not caught"; exit 1; fi; \
	done
	@# Same program with the D-caches off (wires): LL/SC and the I-cache snoop still hold
	@rm -rf obj_dir_coh_nc_tb
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module mips32_1x4_coh_tb -GDCACHE_EN=0 -I$(MIPS32_1X4_HVL_DIRECTORY) $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_coh_nc_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_coh_tb.sv \
	    > obj_dir_coh_nc_tb.log 2>&1 || { cat obj_dir_coh_nc_tb.log; exit 1; }
	@for w in $(COH_CHECK_WAITS); do \
		./obj_dir_coh_nc_tb/sim +WAITS=$$w | tee -a coh_check.log | grep -E '^INFO|^PASS|^FAIL'; \
	done
	@test "$$(grep -c '^PASS: mips32_1x4_coh_tb' coh_check.log)" -eq $$(( 2 * $(words $(COH_CHECK_WAITS)) ))
	@echo "[coh_check] D-caches off, mutant +MUT_NO_ISNOOP (must fail)"
	@if ./obj_dir_coh_nc_tb/sim +MUT_NO_ISNOOP | tee -a coh_check.log | grep -q '^PASS: mips32_1x4_coh_tb'; then \
		echo "FAIL: mutant +MUT_NO_ISNOOP not caught"; exit 1; fi
	@echo "PASS: coh_check"

# FEAT-015 step 6 measurement: W1 (private data, mips32_1x4_perf_tb) and W2 (the coherency
# program) with D-caches on and off at fixed bus latencies. Prints PERF lines; fails only if
# a run gives wrong results.
PERF_LATS ?= 0 4 8

perf_report: coh_check
	@rm -rf obj_dir_perf_tb obj_dir_perf_nc_tb perf_report.log
	@for en in 1 0; do \
		obj=obj_dir_perf_tb; [ $$en = 0 ] && obj=obj_dir_perf_nc_tb; \
		CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
		    --top-module mips32_1x4_perf_tb -GDCACHE_EN=$$en -I$(MIPS32_1X4_HVL_DIRECTORY) $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $$obj -o sim \
		    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_perf_tb.sv \
		    > $$obj.log 2>&1 || { cat $$obj.log; exit 1; }; \
	done
	@for l in $(PERF_LATS); do \
		for b in obj_dir_perf_tb obj_dir_perf_nc_tb obj_dir_coh_tb obj_dir_coh_nc_tb; do \
			./$$b/sim +LAT=$$l | tee -a perf_report.log | grep -E '^PERF|^FAIL'; \
		done; \
	done
	@test "$$(grep -cE '^PASS: mips32_1x4_(perf|coh)_tb' perf_report.log)" -eq $$(( 4 * $(words $(PERF_LATS)) ))
	@echo "PASS: perf_report"

# FEAT-039: cycles per instruction of four fetch kernels through icache_4kb; a loop inside
# one line must need no I-cache fetch (step 2), and the defer mutant must fail.
FETCH_LATS ?= 0 4 8

fetch_cpi:
	@rm -rf obj_dir_fetch_cpi_tb fetch_cpi.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module fetch_cpi_tb $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_fetch_cpi_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/fetch_cpi_tb.sv \
	    > obj_dir_fetch_cpi_tb.log 2>&1 || { cat obj_dir_fetch_cpi_tb.log; exit 1; }
	@# The same kernels without the line port (four AHB beats per line), for comparison
	@rm -rf obj_dir_fetch_cpi_nlp_tb
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module fetch_cpi_tb -GLINE_PORT=0 $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_fetch_cpi_nlp_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/fetch_cpi_tb.sv \
	    > obj_dir_fetch_cpi_nlp_tb.log 2>&1 || { cat obj_dir_fetch_cpi_nlp_tb.log; exit 1; }
	@for l in $(FETCH_LATS); do \
		for b in obj_dir_fetch_cpi_tb obj_dir_fetch_cpi_nlp_tb; do \
			./$$b/sim +LAT=$$l | tee -a fetch_cpi.log | grep -E '^FETCH|^PASS|^FAIL'; \
		done; \
	done
	@test "$$(grep -c '^PASS: fetch_cpi_tb' fetch_cpi.log)" -eq $$(( 2 * $(words $(FETCH_LATS)) ))
	@echo "[fetch_cpi] mutant +MUT_NO_DEFER (must fail)"
	@if ./obj_dir_fetch_cpi_nlp_tb/sim +MUT_NO_DEFER | tee -a fetch_cpi.log | grep -q '^PASS: fetch_cpi_tb'; then \
		echo "FAIL: mutant +MUT_NO_DEFER not caught"; exit 1; fi
	@echo "[fetch_cpi] mutant +MUT_NO_EARLY (must fail)"
	@if ./obj_dir_fetch_cpi_tb/sim +MUT_NO_EARLY | tee -a fetch_cpi.log | grep -q '^PASS: fetch_cpi_tb'; then \
		echo "FAIL: mutant +MUT_NO_EARLY not caught"; exit 1; fi
	@for m in MUT_NO_NEXT MUT_NO_HINT; do \
		echo "[fetch_cpi] mutant +$$m (must fail)"; \
		if ./obj_dir_fetch_cpi_tb/sim +$$m | tee -a fetch_cpi.log | grep -q '^PASS: fetch_cpi_tb'; then \
			echo "FAIL: mutant +$$m not caught"; exit 1; fi; \
	done
	@echo "PASS: fetch_cpi"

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

# Run control (START_PC / CORE_RUN): cores 1-3 held in reset until core 0 releases them
run_check:
	@rm -rf obj_dir_run_tb run_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module mips32_1x4_run_tb $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_run_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_run_tb.sv \
	    > obj_dir_run_tb.log 2>&1 || { cat obj_dir_run_tb.log; exit 1; }
	@for w in $(IRQ_CHECK_WAITS); do \
		./obj_dir_run_tb/sim +WAITS=$$w | tee -a run_check.log | grep -E '^INFO|^----|^PASS|^FAIL'; \
	done
	@test "$$(grep -c '^PASS: mips32_1x4_run_tb' run_check.log)" -eq $(words $(IRQ_CHECK_WAITS))

# Per-core FPU (cpu/fpu_integration): FPU_ENABLE = 4'b0111, every core rounds 1/3 in its
# own FCSR.RM at the same time; core 3 has no CP1 and takes Coprocessor Unusable
fpu_check:
	@rm -rf obj_dir_fpu_tb fpu_check.log
	@CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module mips32_1x4_fpu_tb $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_fpu_tb -o sim \
	    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_fpu_tb.sv \
	    > obj_dir_fpu_tb.log 2>&1 || { cat obj_dir_fpu_tb.log; exit 1; }
	@for w in $(IRQ_CHECK_WAITS); do \
		./obj_dir_fpu_tb/sim +WAITS=$$w | tee -a fpu_check.log | grep -E '^INFO|^----|^PASS|^FAIL'; \
	done
	@test "$$(grep -c '^PASS: mips32_1x4_fpu_tb' fpu_check.log)" -eq $(words $(IRQ_CHECK_WAITS))

# mips32_1 options and per-core inputs (FEAT-051): OPTS = 1 builds SHADOW_SETS = 4, BIG_ENDIAN,
# EJTAG, MIPS16 and SMALL_PAGES on every core, with 32 TLB entries, OPTS = 0 the defaults; nmi, soft_reset and dint each reach
# one core only
opts_check:
	@rm -rf obj_dir_opts_tb_0 obj_dir_opts_tb_1 opts_check.log
	@for o in 0 1; do \
		CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
		    --top-module mips32_1x4_opts_tb -GOPTS=$$o $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_opts_tb_$$o -o sim \
		    $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_opts_tb.sv \
		    > obj_dir_opts_tb_$$o.log 2>&1 || { cat obj_dir_opts_tb_$$o.log; exit 1; }; \
		for w in $(IRQ_CHECK_WAITS); do \
			./obj_dir_opts_tb_$$o/sim +WAITS=$$w | tee -a opts_check.log | grep -E '^INFO|^----|^PASS|^FAIL'; \
		done; \
	done
	@test "$$(grep -c '^PASS: mips32_1x4_opts_tb' opts_check.log)" -eq $$((2 * $(words $(IRQ_CHECK_WAITS))))

# JTAG debug (HW-017): mips32_1x4 with DEBUG_ENABLE = 1 driven through scans, as the host
# tool drives it. Runs at each DEBUG_CHECK_RUNS entry (plusargs, comma separated); then two
# source mutants, whose debug stores the D-caches or the I-caches do not snoop, must fail.
DEBUG_CHECK_RUNS ?= +WAITS=0 +WAITS=3 +WAITS=0,+TCK_HALF=20
DEBUG_TB_CMD = CCACHE_DISABLE=1 $(VERILATOR) --binary --timing -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP -sv \
	    --top-module mips32_1x4_debug_tb $(addprefix -I,$(VERILOG_INCLUDE)) -o sim

debug_check:
	@rm -rf obj_dir_debug_tb obj_dir_debug_mut_* debug_check.log
	@$(DEBUG_TB_CMD) --Mdir obj_dir_debug_tb $(VERILOG_HDL_FILES) $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_debug_tb.sv \
	    > obj_dir_debug_tb.log 2>&1 || { cat obj_dir_debug_tb.log; exit 1; }
	@for r in $(DEBUG_CHECK_RUNS); do \
		./obj_dir_debug_tb/sim $$(echo $$r | tr ',' ' ') | tee -a debug_check.log | grep -E '^INFO|^----|^PASS|^FAIL'; \
	done
	@test "$$(grep -c '^PASS: mips32_1x4_debug_tb' debug_check.log)" -eq $(words $(DEBUG_CHECK_RUNS))
	@for mut in dcache icache; do \
		echo "[debug_check] mutant: $$mut ignores debug stores (must fail)"; \
		mkdir -p obj_dir_debug_mut_$$mut; \
		if [ $$mut = dcache ]; then \
			sed 's/^\( *\.i_snoop *(w_snoop\) && (w_d_master != D_GW.(core_id))),/\1 \&\& (w_d_master < D_GW'"'"'(NUM_CORES)) \&\& (w_d_master != D_GW'"'"'(core_id))),/' \
			    $(WRAPPER_FILE) > obj_dir_debug_mut_$$mut/mips32_1x4.sv; \
		else \
			sed 's/^\( *\.i_snoop *(w_snoop\)),/\1 \&\& (w_d_master < D_GW'"'"'(NUM_CORES))),/' \
			    $(WRAPPER_FILE) > obj_dir_debug_mut_$$mut/mips32_1x4.sv; \
		fi; \
		grep -q "w_snoop && (w_d_master < D_GW'(NUM_CORES))" obj_dir_debug_mut_$$mut/mips32_1x4.sv || { echo "FAIL: $$mut mutant not applied"; exit 1; }; \
		$(DEBUG_TB_CMD) --Mdir obj_dir_debug_mut_$$mut \
		    $(filter-out $(WRAPPER_FILE),$(VERILOG_HDL_FILES)) obj_dir_debug_mut_$$mut/mips32_1x4.sv \
		    $(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_debug_tb.sv > obj_dir_debug_mut_$$mut.log 2>&1 \
		    || { cat obj_dir_debug_mut_$$mut.log; exit 1; }; \
		if ./obj_dir_debug_mut_$$mut/sim 2>&1 | tee -a debug_check.log | grep -E '^FAIL' | head -3 | grep -q .; then :; \
		else echo "FAIL: $$mut mutant not caught"; exit 1; fi; \
	done
	@echo "PASS: debug_check"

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
