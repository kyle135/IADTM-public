# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
# Define System Variables
SHELL := /bin/bash
WHOAMI := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#------------------------------------------------------------------------------
# Design variables
IP_NAME := cpu
UNIT_NAME := mips32_1
TOP_NAME := mips32_1
# Heavy SV use (packages, typed/string params) — use the slang frontend
# for LibreLane synthesisesis instead of the native read_verilog -sv reader.

LIBRELANE_CLOCK_PORT := i_clk
# The default strategy (AREA 0) does not finish on the FPU's logic, over 1,000 gates deep:
# abc was still in its fraig_restore step after 7.5 hours. \u0020 is a JSON space, as Make
# splits this list at spaces.
LIBRELANE_CONFIG_OVERRIDES ?= 'SYNTH_STRATEGY="AREA\u00203"'
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(TOP_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS := $(sort $(MIPS32_1_TOPS))
C_INCLUDE := $(call uniq, $(ALL_C_INCLUDE))
C_FILES := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))
# The C models the UVM bench builds include each other's headers.
VERILATOR_CFLAGS += $(addprefix -I,$(C_INCLUDE))
TB_NAME := mips32_1_tb
#------------------------------------------------------------------------------
# Place and route of the core alone (README section 9.3). PNR_PARAMS takes parameters
# of mips32_1 (PNR_PARAMS="FPU_ENABLE=0"); PNR_TAG names the run's directory.
PNR_PERIOD ?= 27
PNR_PARAMS ?=
PNR_TAG ?= default
XILINX_PNR_PART ?= xc7z020clg484-1
XILINX_PNR_DIR = .xilinx_pnr/$(PNR_TAG)
ASSERT_TB_NAME := mips32_1_assert_tb
ASSERT_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(ASSERT_TB_NAME).sv
QUESTA_ASSERT_TB_FILE := $(call to_win,$(ASSERT_TB_FILE))
OS_SMOKE_TB_NAME := mips32_1_os_smoke_tb
OS_SMOKE_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(OS_SMOKE_TB_NAME).sv
OS_SMOKE_ROM ?= $(MIPS32_1_HVL_DIRECTORY)/rom/mips32_os_min.hex
REFILL_TB_NAME := mips32_1_refill_tb
REFILL_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(REFILL_TB_NAME).sv
BRANCH_TB_NAME := mips32_1_branch_tb
BRANCH_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(BRANCH_TB_NAME).sv
EXCEPTION_TB_NAME := mips32_1_exception_tb
EXCEPTION_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(EXCEPTION_TB_NAME).sv
COP2_TB_NAME := mips32_1_cop2_tb
COP2_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(COP2_TB_NAME).sv
R2_TB_NAME := mips32_1_r2_tb
R2_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(R2_TB_NAME).sv
EJTAG_TB_NAME := mips32_1_ejtag_tb
EJTAG_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(EJTAG_TB_NAME).sv
OCD_TB_NAME := mips32_1_ocd_tb
OCD_TB_FILES := $(MIPS32_1_HVL_DIRECTORY)/ocd/$(OCD_TB_NAME).sv $(MIPS32_1_HVL_DIRECTORY)/ocd/remote_bitbang.cpp
OPENOCD ?= /NAS/tools/openocd/0.12.0/bin/openocd
TLB_TB_NAME := mips32_1_tlb_tb
TLB_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(TLB_TB_NAME).sv

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
# Clean
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f *.bin
	-rm -f *.hex
	-rm -f *.o
	-rm -f program
	-rm -rf obj_dir obj_dir_*

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp

# Directed OS smoke without UVM dependencies.
verilator_os_smoke:
	@if [ -z "$(VERILATOR)" ]; then \
		echo "[verilator] ERROR: verilator not found in PATH" 1>&2; \
		exit 1; \
	fi
	$(VERILATOR) --binary --sv --timing --top-module $(OS_SMOKE_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(OS_SMOKE_TB_NAME) -o V$(OS_SMOKE_TB_NAME) $(VERILOG_HDL_FILES) $(OS_SMOKE_TB_FILE)
	./obj_dir_$(OS_SMOKE_TB_NAME)/V$(OS_SMOKE_TB_NAME) +HEX_FILE=$(OS_SMOKE_ROM)

# Directed instruction-line refill check (BUG-028) without UVM dependencies.
verilator_refill_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(REFILL_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(REFILL_TB_NAME) -o V$(REFILL_TB_NAME) $(VERILOG_HDL_FILES) $(REFILL_TB_FILE)
	./obj_dir_$(REFILL_TB_NAME)/V$(REFILL_TB_NAME)

# Directed branch/jump checks with line-buffer hits (BUG-032).
verilator_branch_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(BRANCH_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(BRANCH_TB_NAME) -o V$(BRANCH_TB_NAME) $(VERILOG_HDL_FILES) $(BRANCH_TB_FILE)
	./obj_dir_$(BRANCH_TB_NAME)/V$(BRANCH_TB_NAME)

# Directed end-to-end exception checks (FEAT-001): fetch TLB miss, SYSCALL, SYSCALL in a delay slot,
# an interrupt on MADD and on MSUB (BUG-035), and PREF as a no-op (BUG-036).
verilator_exception_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(EXCEPTION_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(EXCEPTION_TB_NAME) -o V$(EXCEPTION_TB_NAME) $(VERILOG_HDL_FILES) $(EXCEPTION_TB_FILE)
	./obj_dir_$(EXCEPTION_TB_NAME)/V$(EXCEPTION_TB_NAME)

# Directed CP2 port checks (COP2_ENABLE = 1): CpU without CU2, MTC2/MFC2, CTC2/CFC2,
# LWC2/SWC2, a command with the busy stall, BC2T/BC2F and Config1.C2.
verilator_cop2_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(COP2_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(COP2_TB_NAME) -o V$(COP2_TB_NAME) $(VERILOG_HDL_FILES) $(COP2_TB_FILE)
	./obj_dir_$(COP2_TB_NAME)/V$(COP2_TB_NAME)

# Directed EJTAG probe checks (FEAT-086 11c): the bench drives the TAP as a probe:
# IDCODE, IMPCODE, BYPASS, the ECR, EjtagBrk, dmseg accesses (PrAcc), FASTDATA and EJTAGBOOT.
verilator_ejtag_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(EJTAG_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(EJTAG_TB_NAME) -o V$(EJTAG_TB_NAME) $(VERILOG_HDL_FILES) $(EJTAG_TB_FILE)
	./obj_dir_$(EJTAG_TB_NAME)/V$(EJTAG_TB_NAME)

# OpenOCD drives the core (FEAT-086 11d): the bench serves OpenOCD's remote_bitbang adapter
# on a TCP port, and OpenOCD's mips_m4k target halts, reads and writes memory and registers,
# steps, breaks and resets the core (hvl/ocd/ocd_check.tcl). Needs OpenOCD (OPENOCD=...).
verilator_ocd_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(OCD_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(OCD_TB_NAME) -o V$(OCD_TB_NAME) $(VERILOG_HDL_FILES) $(OCD_TB_FILES)
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(OCD_TB_NAME) -GBE=1 -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(OCD_TB_NAME)_be -o V$(OCD_TB_NAME) $(VERILOG_HDL_FILES) $(OCD_TB_FILES)
	$(MIPS32_1_HVL_DIRECTORY)/ocd/run_ocd_check.sh ./obj_dir_$(OCD_TB_NAME)/V$(OCD_TB_NAME) $(OPENOCD) little
	$(MIPS32_1_HVL_DIRECTORY)/ocd/run_ocd_check.sh ./obj_dir_$(OCD_TB_NAME)_be/V$(OCD_TB_NAME) $(OPENOCD) big

# Directed Release 2 checks (FEAT-051 step 2): Config.AR, DI/EI, WAIT and its wake-up,
# EHB, and JR.HB dropping the fetch line buffer.
verilator_r2_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(R2_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(R2_TB_NAME) -o V$(R2_TB_NAME) $(VERILOG_HDL_FILES) $(R2_TB_FILE)
	./obj_dir_$(R2_TB_NAME)/V$(R2_TB_NAME)

# Directed 4KEc TLB checks (FEAT-051 step 3): register masks, Wired/Random, dual entries,
# C, ASID and G, 16 KB pages, TLBR/TLBP/TLBWR, the TLB exceptions with EntryHi/Context,
# Machine Check on a duplicate entry, kseg2, and a fetch through the TLB.
# Three builds: the default, 1 KB pages (SMALL_PAGES), and the 4KEc's 32-entry TLB with both
verilator_tlb_check:
	$(MAKE) tlb_check_one SMALL_PAGES=0 TLB_N=16
	$(MAKE) tlb_check_one SMALL_PAGES=1 TLB_N=16
	$(MAKE) tlb_check_one SMALL_PAGES=1 TLB_N=32

SMALL_PAGES ?= 0
TLB_N       ?= 16
TLB_CHECK   := $(SMALL_PAGES)_$(TLB_N)
tlb_check_one:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module $(TLB_TB_NAME) -GSMALL_PAGES=$(SMALL_PAGES) -GTLB_N=$(TLB_N) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(TLB_TB_NAME)_$(TLB_CHECK) -o V$(TLB_TB_NAME) $(VERILOG_HDL_FILES) $(TLB_TB_FILE)
	./obj_dir_$(TLB_TB_NAME)_$(TLB_CHECK)/V$(TLB_TB_NAME) | tee tlb_check_$(TLB_CHECK).log
	@grep -q 'SIMULATION PASS' tlb_check_$(TLB_CHECK).log

# The directed benches on a core with the 4KEc's options built together (FULL = 1: EJTAG,
# MIPS16, SMALL_PAGES, 4 shadow sets, 32 TLB entries): ordinary code must not notice.
# The exception bench's build takes the most memory, about 10 GB.
FULL_BENCHES  := branch r2 refill cop2 tlb exception
FULL_TLB_ARGS := -GSMALL_PAGES=1 -GTLB_N=32
verilator_full_check: $(addprefix full_check_,$(FULL_BENCHES))
full_check_%:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_$*_tb -GFULL=1 $(if $(filter tlb,$*),$(FULL_TLB_ARGS)) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_full_$* -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HVL_DIRECTORY)/mips32_1_$*_tb.sv
	./obj_dir_full_$*/sim > full_check_$*.log
	@if grep -F '[FAIL]' full_check_$*.log; then exit 1; fi
	@echo "FULL $*: $$(grep -cF '[PASS]' full_check_$*.log) checks pass"

# Settings nothing else builds: 2 shadow sets, and EJTAG with no hardware breakpoints
# (BRK = 0); BRK = 1 is the same program where the breakpoints must fire
verilator_options_check: options_check_0 options_check_1
options_check_%:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_options_tb -GBRK=$* -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_options_$* -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HVL_DIRECTORY)/mips32_1_options_tb.sv
	./obj_dir_options_$*/sim | tee options_check_$*.log
	@grep -q 'SIMULATION PASS' options_check_$*.log

# The R3000 caches (r3000_caches: IsC, SwC, PZ, SR.CM and SR.PE, bus errors) against a model
# at each setting of the parameters: R2000 0 and 1, and ISOLATE_UNCACHED = 0 (_u) with each
R3K_CACHES_VARIANTS := r3000 r2000 r3000_u r2000_u
verilator_r3000_caches_check: $(addprefix r3000_caches_check_,$(R3K_CACHES_VARIANTS))
	@echo "R3000 caches: $(words $^) settings pass"
r3000_caches_check_%:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module r3000_caches_tb $(if $(findstring r2000,$*),-GR2000=1) $(if $(findstring _u,$*),-GISOLATE_UNCACHED=0) -Wno-fatal -Wno-TIMESCALEMOD --Mdir obj_dir_$*_caches -o sim $(MIPS32_1_HDL_DIRECTORY)/r3000_caches.sv $(MIPS32_1_HVL_DIRECTORY)/r3000_caches_tb.sv
	for s in 1 2 3 4 5; do ./obj_dir_$*_caches/sim +SEED=$$s || exit 1; done | tee r3000_caches_check_$*.log
	@test $$(grep -c 'SIMULATION PASS' r3000_caches_check_$*.log) = 5

# The core as the SGI IRIS 4D's CPU: R3000A, BIG_ENDIAN, TLB_ENABLE, FPU_ENABLE and R3K_CACHES
# with r3000_caches, at no, few and many wait states, with ISOLATE_UNCACHED 1 (the 4D/70) and
# 0 (what the 4D/340's PROM needs). Needs a MIPS gcc (MIPS_CROSS).
MIPS_CROSS ?= mips-linux-gnu-
verilator_r3000_check: r3000_check_1 r3000_check_0
	@echo "R3000 core: ISOLATE_UNCACHED 1 and 0 pass"
r3000_check_%:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_r3000_tb -GISOLATE_UNCACHED=$* -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_r3000_$* -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HDL_DIRECTORY)/r3000_caches.sv $(MIPS32_1_HVL_DIRECTORY)/mips32_1_r3000_tb.sv
	$(MIPS_CROSS)gcc -DISOLATE_UNCACHED=$* -EB -march=r3000 -mfp32 -mhard-float -mabi=32 -mno-abicalls -fno-pic -nostdlib -Wl,-Ttext=0xBFC00000 -Wl,-e,_start -Wl,--build-id=none -o obj_dir_r3000_$*/test.elf $(MIPS32_1_HVL_DIRECTORY)/r3000/r3000_test.S
	$(MIPS_CROSS)objcopy -O binary -j .text obj_dir_r3000_$*/test.elf obj_dir_r3000_$*/test.bin
	od -An -v -tx1 -w4 obj_dir_r3000_$*/test.bin | tr -d ' ' > obj_dir_r3000_$*/test.hex
	for s in 1 2 3 4 5 6 7 8; do for w in 0 3 12; do ./obj_dir_r3000_$*/sim +HEX=obj_dir_r3000_$*/test.hex +SEED=$$s +WAIT=$$w || exit 1; done; done | tee r3000_check_$*.log
	@test $$(grep -c 'SIMULATION PASS' r3000_check_$*.log) = 24

# The FPA as an R2010 (FPA_R2010 = 1): random operations, with the last-result latch, against
# r3010_ref.py and the SGI 4D/70 model's FPU
R2010_SEEDS := 1 2 3 4 5 6 7 8
verilator_r2010_check: $(addprefix r2010_check_,$(R2010_SEEDS))
	@echo "R2010: $(words $^) programs pass"
r2010_build:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_r3000_tb -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_r2010 -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HDL_DIRECTORY)/r3000_caches.sv $(MIPS32_1_HVL_DIRECTORY)/mips32_1_r3000_tb.sv
r2010_check_%: r2010_build
	python3 $(MIPS32_1_HVL_DIRECTORY)/r3000/r2010_random.py --seed $* obj_dir_r2010/fp$*.S
	$(MIPS_CROSS)gcc -EB -march=r3000 -mfp32 -mhard-float -mabi=32 -mno-abicalls -fno-pic -nostdlib -Wl,-Ttext=0xBFC00000 -Wl,-e,_start -Wl,--build-id=none -o obj_dir_r2010/fp$*.elf obj_dir_r2010/fp$*.S
	$(MIPS_CROSS)objcopy -O binary -j .text obj_dir_r2010/fp$*.elf obj_dir_r2010/fp$*.bin
	od -An -v -tx1 -w4 obj_dir_r2010/fp$*.bin | tr -d ' ' > obj_dir_r2010/fp$*.hex
	./obj_dir_r2010/sim +HEX=obj_dir_r2010/fp$*.hex +SEED=$* +WAIT=1 | tee r2010_check_$*.log
	@grep -q 'SIMULATION PASS' r2010_check_$*.log

# Random multiply, divide and Hi/Lo programs with interrupts, on the core with
# MULTIPLY_PIPE 0 and 1, against a model in the bench
verilator_multiply_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_multiply_tb -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_multiply -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HVL_DIRECTORY)/mips32_1_multiply_tb.sv
	for s in 1 2 3 4; do ./obj_dir_multiply/sim +SEED=$$s || exit 1; done | tee multiply_check.log
	@test $$(grep -c 'SIMULATION PASS' multiply_check.log) = 4

# Random programs of loads, stores, LL/SC and TLB faults, with interrupts, on the core with
# ADDRESS_PIPE 0 and 1, against a model in the bench
verilator_address_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_address_tb -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_address -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HVL_DIRECTORY)/mips32_1_address_tb.sv
	for s in 1 2 3 4; do ./obj_dir_address/sim +SEED=$$s || exit 1; done | tee address_check.log
	@test $$(grep -c 'SIMULATION PASS' address_check.log) = 4

# Random programs on the core with FAST_ADD 0 and 1 side by side, which must drive the same buses
# in every clock
verilator_fast_add_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_fast_add_tb -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_fast_add -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HVL_DIRECTORY)/mips32_1_fast_add_tb.sv
	for s in 1 2 3 4; do ./obj_dir_fast_add/sim +SEED=$$s || exit 1; done | tee fast_add_check.log
	@test $$(grep -c 'SIMULATION PASS' fast_add_check.log) = 4

# Random programs of TLB writes on the core with TLB_WRITE_PIPE 0 and 1, which must store the same
verilator_tlb_write_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_tlb_write_tb -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_tlb_write -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HVL_DIRECTORY)/mips32_1_tlb_write_tb.sv
	for s in 1 2 3 4; do ./obj_dir_tlb_write/sim +SEED=$$s || exit 1; done | tee tlb_write_check.log
	@test $$(grep -c 'SIMULATION PASS' tlb_write_check.log) = 4

# Random programs of FP compares on the core with FP_CMP_STAGE 0 and 1, which must store the same
verilator_fp_compare_check:
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_fp_compare_tb -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_fp_compare -o sim $(VERILOG_HDL_FILES) $(MIPS32_1_HVL_DIRECTORY)/mips32_1_fp_compare_tb.sv
	for s in 1 2 3 4; do ./obj_dir_fp_compare/sim +SEED=$$s || exit 1; done | tee fp_compare_check.log
	@test $$(grep -c 'SIMULATION PASS' fp_compare_check.log) = 4

# The directed benches on the core as asic_top sets it: ADDRESS_PIPE = 1, MULTIPLY_PIPE = 1 in the
# bench that has it, and FAST_ADD = TLB_WRITE_PIPE = FP_CMP_STAGE = 1 through a copy of mips32_1.sv, since the
# benches leave them alone
ASIC_BENCHES := branch r2 refill cop2 tlb ejtag options exception
verilator_asic_core_check: $(addprefix asic_core_check_,$(ASIC_BENCHES))
ASIC_CORE_FILE := obj_dir_asic_core/mips32_1.sv
$(ASIC_CORE_FILE): $(MIPS32_1_HDL_DIRECTORY)/mips32_1.sv
	@mkdir -p $(@D)
	sed -E "s/^( *parameter bit +(FAST_ADD|TLB_WRITE_PIPE|FP_CMP_STAGE) *= 1'b)0/\11/" $< > $@
	@test $$(grep -cE "(FAST_ADD|TLB_WRITE_PIPE|FP_CMP_STAGE) *= 1'b1" $@) = 3
asic_core_check_%: $(ASIC_CORE_FILE)
	$(VERILATOR) --binary --sv --timing -j $(VERILATOR_BUILD_JOBS) --top-module mips32_1_$*_tb -GADDRESS_PIPE=1 $(if $(filter exception,$*),-GMULTIPLY_PIPE=1) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_asic_$* -o sim $(patsubst %/mips32_1/hdl/mips32_1.sv,$(ASIC_CORE_FILE),$(VERILOG_HDL_FILES)) $(MIPS32_1_HVL_DIRECTORY)/mips32_1_$*_tb.sv
	./obj_dir_asic_$*/sim > asic_core_check_$*.log
	@if grep -F '[FAIL]' asic_core_check_$*.log; then exit 1; fi
	@echo "ASIC core $*: $$(grep -cF '[PASS]' asic_core_check_$*.log) checks pass"

verilator_assert_smoke:
	$(VERILATOR) --binary --sv --timing --top-module $(ASSERT_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(ASSERT_TB_NAME) -o V$(ASSERT_TB_NAME) $(VERILOG_HDL_FILES) $(ASSERT_TB_FILE)
	./obj_dir_$(ASSERT_TB_NAME)/V$(ASSERT_TB_NAME) +SYNC_ONLY

# Focused lint target for CPU RTL only; avoids unrelated HVL package parsing.
verilator_core_lint:
	@if [ -z "$(VERILATOR)" ]; then \
		echo "[verilator] ERROR: verilator not found in PATH" 1>&2; \
		exit 1; \
	fi
	$(VERILATOR) --sv --lint-only --top-module $(TOP_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES)

# Compile MIPS Code
compile_c_code:
	$(MAKE) -C sw all
	@echo "[mips32_1] sw/program.hex ready"

# Convenience target to just ensure hex exists
program.hex: compile_c_code
	@true

# Simulate
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

# Standalone opcode-sweep-only UVM run (without full master-sequence flow).
vcs_opcode_sweep: .vcs.compile.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		./$(top)_tb.simv \
			+UVM_TESTNAME=mips32_1_test_opcode_sweep \
			-l $(top)_vcs_opcode_sweep_sim.log; \
	)

# VCS directed assertion smoke (no UVM dependency)
vcs_assert_smoke: display_design_information
	@set -o pipefail; \
	$(VCS) \
		-full64 \
		-sverilog \
		-timescale=1ns/1ns \
		+lint=TFIPC-L \
		$(addprefix +incdir+,$(VERILOG_INCLUDE)) \
		$(addprefix +incdir+,$(VCS_SOURCE_DIRS)) \
		+define+YEAR=$(YEAR) \
		+define+MONTH=$(MONTH) \
		+define+DAY=$(DAY) \
		+define+HOUR=$(HOUR) \
		+define+MINUTE=$(MINUTE) \
		+define+SECOND=$(SECOND) \
		-top $(ASSERT_TB_NAME) \
		-o $(ASSERT_TB_NAME).simv \
		-l $(ASSERT_TB_NAME)_vcs_compile.log \
		$(VCS_ORDERED_HDL_FILES) \
		$(ASSERT_TB_FILE); \
	./$(ASSERT_TB_NAME).simv -l $(ASSERT_TB_NAME)_vcs_sim.log

# Questa assertion smoke (no constrained-random / no covergroups / no UVM)
questa_assert_smoke: .questa.comp_sv.timestamp
	@if [ "$(QUESTA_AVAILABLE)" = "0" ]; then \
		echo "[questa] ERROR: QuestaSim not found. Set QUESTA_HOME to a valid install root." 1>&2; \
		exit 1; \
	fi
	$(VLOG) \
		-64 \
		-sv \
		-suppress 12110 \
		$(QUESTA_ASSERT_TB_FILE)
	set -o pipefail; \
	$(VSIM) \
		-work $(IP_NAME)_$(UNIT_NAME)_work \
		-c \
		-title "$(IP_NAME)_$(ASSERT_TB_NAME)" \
		-do "run -all; quit -f" \
		-voptargs=+acc \
		-t ns \
		$(ASSERT_TB_NAME) \
		| tee $(IP_NAME)_$(ASSERT_TB_NAME)_vsim.log

# Synthesize

.PHONY: clean compile_c_code program.hex verilator_all xilinx_all questa_all questa_assert_smoke vcs_opcode_sweep vcs_assert_smoke verilator_compile_for_simulation verilator_os_smoke verilator_refill_check verilator_branch_check verilator_exception_check verilator_cop2_check verilator_r2_check verilator_ejtag_check verilator_ocd_check verilator_assert_smoke verilator_multiply_check verilator_address_check verilator_fast_add_check verilator_tlb_write_check verilator_fp_compare_check verilator_asic_core_check verilator_core_lint synthesize_design

.PHONY: xilinx_pnr
xilinx_pnr:
	mkdir -p $(XILINX_PNR_DIR)
	printf '%s\n' $(FPGA_SYNTH_HDL_FILES) > $(XILINX_PNR_DIR)/sources.f
	printf '%s\n' $(FPGA_SYNTH_INCLUDE_DIRS) > $(XILINX_PNR_DIR)/includes.f
	cd $(XILINX_PNR_DIR) && $(XILINX_SYNTH_VIVADO) -mode batch -nojournal -notrace -log vivado.log \
		-source $(CURDIR)/syn/pnr_vivado.tcl \
		-tclargs $(XILINX_PNR_PART) $(PNR_PERIOD) sources.f includes.f $(PNR_PARAMS)
