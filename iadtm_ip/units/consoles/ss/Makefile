# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Sega Saturn console unit — standalone lint/build/sim flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := consoles
UNIT_NAME := ss
TOP_NAME  := ss
VERILATOR_USE_UVM := 0

# One C++ compile job by default: the top bench carries mot_68000, and parallel jobs
# have exhausted memory on the shared hosts (as for md). Override when the host is idle.
VERILATOR_BUILD_JOBS ?= 1

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/ss_filelist.mk)

.DEFAULT_GOAL := help

TOPS := $(sort $(SS_TOPS))
# Questa 2021.1 with +acc (tools.mk's default) miscompiles ss_b16_tb and ss_cbus_tb, which
# then report mismatches that are not there, and stops with an internal error on ss_ddr_tb
# and ss_ddr_arb_tb. With -O0 alone all four pass, as they do in Verilator.
QUESTA_VOPTARGS := -O0
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Gate 0 lint: the whole design with -Wall. Warnings are counted, errors fail.
#------------------------------------------------------------------------------
top_lint:
	$(VERILATOR) --lint-only --sv -Wall -Wno-fatal --top-module ss \
	    $(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES) > ss_top_lint.log 2>&1 || true
	@if grep -q '%Error' ss_top_lint.log; then grep '%Error' ss_top_lint.log; exit 1; fi
	@echo "top_lint: no errors, $$(grep -c '%Warning' ss_top_lint.log) warnings (ss_top_lint.log)"

#------------------------------------------------------------------------------
# Gate 1 SH-2 trace suite: directed (sw/cpu/*.S, built with sh-elf GCC) and
# constrained-random (sw/tools/sh2_random.py) programs run on hit_sh2 alone
# (hvl/ss_sh2_trace_tb.sv, SH1 = 0 and SH1 = 1 builds) and on sw/tools/sh2_ref.py,
# and the traces must match (sw/tools/run_sh2_trace.py).
#------------------------------------------------------------------------------
SH2_TRACE_TB        := ss_sh2_trace_tb
SH2_TRACE_SOURCES   := $(HIT_SH2_SOURCES) \
                       $(SS_HVL_DIRECTORY)/ss_sh2_trace_monitor.sv \
                       $(SS_HVL_DIRECTORY)/$(SH2_TRACE_TB).sv
SH2_TRACE_DIR       := obj_dir_$(SH2_TRACE_TB)
SH2_TRACE_SH1_DIR   := obj_dir_$(SH2_TRACE_TB)_sh1
SH2_TRACE_TESTS     := branch exceptions muldiv interrupts irl_auto nmi sh1_illegal \
                       onchip_access manual_reset sleep_wake intc divu frt wdt bsc stubs \
                       cache dmac load_mac no_dshift
SH2_TRACE_SEEDS     ?= 1-200
SH2_TRACE_SH1_SEEDS ?= 1-50
SH2_TRACE_CACHE_SEEDS ?= 1-50
SH2_TRACE_LENGTH    ?= 2000
SH2_TRACE_WAIT_MAX  ?= 3
SH2_TRACE_CE_GAP    ?= 3
SH2_TRACE_FAST      ?= 0
SH2_TRACE_DMAC      ?= 1
SH2_TRACE_PAIR      ?= 0
SH2_TRACE_WBUF      ?= 0
SH2_TRACE_DSHIFT    ?= 0
SH_CROSS            ?= /NAS/tools/sh-elf/bin/sh-elf-
PYTHON              ?= python3

sh2_trace_build:
	$(VERILATOR) --binary --sv --timing --top-module $(SH2_TRACE_TB) -GSH1=0 -GFAST=$(SH2_TRACE_FAST) -GDMAC=$(SH2_TRACE_DMAC) -GPAIR=$(SH2_TRACE_PAIR) -GWBUF=$(SH2_TRACE_WBUF) -GDSHIFT=$(SH2_TRACE_DSHIFT) \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    --Mdir $(SH2_TRACE_DIR) -o V$(SH2_TRACE_TB) $(SH2_TRACE_SOURCES)
	$(VERILATOR) --binary --sv --timing --top-module $(SH2_TRACE_TB) -GSH1=1 -GFAST=$(SH2_TRACE_FAST) -GDMAC=$(SH2_TRACE_DMAC) -GPAIR=$(SH2_TRACE_PAIR) -GWBUF=$(SH2_TRACE_WBUF) -GDSHIFT=$(SH2_TRACE_DSHIFT) \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    --Mdir $(SH2_TRACE_SH1_DIR) -o V$(SH2_TRACE_TB) $(SH2_TRACE_SOURCES)

# hit_sh2 with FAST = 1, as Greek has it: the same programs and the same traces. Not the
# cycle counts, which are the manual's only with FAST = 0.
sh2_trace_fast:
	$(MAKE) sh2_trace SH2_TRACE_FAST=1 SH2_TRACE_DIR=$(SH2_TRACE_DIR)_fast SH2_TRACE_SH1_DIR=$(SH2_TRACE_SH1_DIR)_fast

# With the write buffer (WBUF = 1), as the Saturn has it: the same traces, with and without
# idle clocks. Not the cycle counts: make sh2_timing has memory that never waits.
sh2_trace_wbuf:
	$(MAKE) sh2_trace sh2_trace_ce SH2_TRACE_WBUF=1 SH2_TRACE_DIR=$(SH2_TRACE_DIR)_wbuf SH2_TRACE_SH1_DIR=$(SH2_TRACE_SH1_DIR)_wbuf

# As Greek has it: FAST = 1, no DMA controller, and the SH-3's SHAD and SHLD, in the random programs too.
# no_dmac.S takes the place of dmac.S, dshift.S that of no_dshift.S.
sh2_trace_greek:
	$(MAKE) sh2_trace SH2_TRACE_FAST=1 SH2_TRACE_PAIR=1 SH2_TRACE_DMAC=0 SH2_TRACE_DSHIFT=1 SH2_TRACE_DIR=$(SH2_TRACE_DIR)_greek SH2_TRACE_SH1_DIR=$(SH2_TRACE_SH1_DIR)_greek \
	    SH2_TRACE_TESTS="$(filter-out dmac no_dshift,$(SH2_TRACE_TESTS)) no_dmac dshift"

sh2_trace: sh2_trace_build
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/run_sh2_trace.py \
	    --sim $(SH2_TRACE_DIR)/V$(SH2_TRACE_TB) --sim-sh1 $(SH2_TRACE_SH1_DIR)/V$(SH2_TRACE_TB) \
	    --build $(SH2_TRACE_DIR)/programs --cross $(SH_CROSS) \
	    --directed $(addprefix $(SS_DIRECTORY)/sw/cpu/,$(addsuffix .S,$(SH2_TRACE_TESTS))) \
	    --seeds $(SH2_TRACE_SEEDS) --sh1-seeds $(SH2_TRACE_SH1_SEEDS) \
	    --cache-seeds $(SH2_TRACE_CACHE_SEEDS) \
	    --length $(SH2_TRACE_LENGTH) --wait-max $(SH2_TRACE_WAIT_MAX) $(if $(filter 1,$(SH2_TRACE_DSHIFT)),--dshift)

# Gate 2 step 5: the same suite with 0 to SH2_TRACE_CE_GAP idle clocks after each i_ce,
# as on a fabric clock faster than the SH-2's; the traces must not change.
sh2_trace_ce: sh2_trace_build
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/run_sh2_trace.py \
	    --sim $(SH2_TRACE_DIR)/V$(SH2_TRACE_TB) --sim-sh1 $(SH2_TRACE_SH1_DIR)/V$(SH2_TRACE_TB) \
	    --build $(SH2_TRACE_DIR)/programs_ce --cross $(SH_CROSS) \
	    --directed $(addprefix $(SS_DIRECTORY)/sw/cpu/,$(addsuffix .S,$(SH2_TRACE_TESTS))) \
	    --seeds $(SH2_TRACE_SEEDS) --sh1-seeds $(SH2_TRACE_SH1_SEEDS) \
	    --cache-seeds $(SH2_TRACE_CACHE_SEEDS) \
	    --length $(SH2_TRACE_LENGTH) --wait-max $(SH2_TRACE_WAIT_MAX) $(if $(filter 1,$(SH2_TRACE_DSHIFT)),--dshift) --ce-gap $(SH2_TRACE_CE_GAP)

# Gate 1 cycle counts: the same programs with memory that answers in the cycle it is
# asked (a cache hit), each instruction's states checked against sw/tools/sh2_timing.py,
# a model of the manual's pipeline (units/cpu/hit_sh2/doc/HIT_SH2_PIPELINE.md).
sh2_timing: sh2_trace_build
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/sh2_timing.py selftest
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/run_sh2_trace.py --timing \
	    --sim $(SH2_TRACE_DIR)/V$(SH2_TRACE_TB) --sim-sh1 $(SH2_TRACE_SH1_DIR)/V$(SH2_TRACE_TB) \
	    --build $(SH2_TRACE_DIR)/timing --cross $(SH_CROSS) \
	    --directed $(addprefix $(SS_DIRECTORY)/sw/cpu/,$(addsuffix .S,$(SH2_TRACE_TESTS))) \
	    --seeds $(SH2_TRACE_SEEDS) --sh1-seeds $(SH2_TRACE_SH1_SEEDS) \
	    --length $(SH2_TRACE_LENGTH)

# Gate 1 fit and timing estimate: hit_sh2 alone, synthesised, placed and routed out of
# context for the ZedBoard's XC7Z020 at twice the Saturn's SH-2 clock (syn/sh2_fit.xdc).
# Reports in $(SH2_FIT_DIR): utilization, timing summary, and the Fmax summary.
SH2_FIT_DIR  := obj_sh2_fit
SH2_FIT_PART := xc7z020clg484-1

sh2_fit:
	@test -x "$(XILINX_SYNTH_VIVADO)" || { echo "sh2_fit: Vivado not found" >&2; exit 1; }
	mkdir -p $(SH2_FIT_DIR)
	printf '%s\n' $(HIT_SH2_SOURCES) > $(SH2_FIT_DIR)/sources.f
	: > $(SH2_FIT_DIR)/includes.f
	cd $(SH2_FIT_DIR) && XILINX_IMPL_OOC=1 $(XILINX_SYNTH_VIVADO) -mode batch -nojournal \
	    -notrace -log hit_sh2.log -source $(IADTM_IP_DIRECTORY)/tools/run_xilinx_impl.tcl \
	    -tclargs hit_sh2 $(SH2_FIT_PART) sources.f includes.f $(SS_DIRECTORY)/syn/sh2_fit.xdc
	@grep -E "Slice LUTs|Slice Registers|DSPs|Block RAM Tile" \
	    $(SH2_FIT_DIR)/hit_sh2_utilization.rpt | head -8

# Gate 2 fit checkpoint 1 (doc/SS_SCOPE.md): the master and slave hit_sh2, each with its
# cache and on-chip modules (syn/ss_sh2_pair.sv), out of context on the XC7Z020: the
# same 57.27 MHz clock as sh2_fit, with i_ce every other clock (syn/sh2_fit_mc.xdc).
SH2_PAIR_FIT_DIR := obj_sh2_pair_fit

sh2_pair_fit:
	@test -x "$(XILINX_SYNTH_VIVADO)" || { echo "sh2_pair_fit: Vivado not found" >&2; exit 1; }
	mkdir -p $(SH2_PAIR_FIT_DIR)
	printf '%s\n' $(HIT_SH2_SOURCES) $(SS_DIRECTORY)/syn/ss_sh2_pair.sv > $(SH2_PAIR_FIT_DIR)/sources.f
	: > $(SH2_PAIR_FIT_DIR)/includes.f
	cd $(SH2_PAIR_FIT_DIR) && XILINX_IMPL_OOC=1 $(XILINX_SYNTH_VIVADO) -mode batch -nojournal \
	    -notrace -log ss_sh2_pair.log -source $(IADTM_IP_DIRECTORY)/tools/run_xilinx_impl.tcl \
	    -tclargs ss_sh2_pair $(SH2_FIT_PART) sources.f includes.f $(SS_DIRECTORY)/syn/sh2_fit_mc.xdc
	@grep -E "Slice LUTs|Slice Registers|DSPs|Block RAM Tile" \
	    $(SH2_PAIR_FIT_DIR)/ss_sh2_pair_utilization.rpt | head -8

# Gate 3 step 1 (doc/SS_GATE3.md): the master and slave on the C-bus, on the whole top
# (hvl/ss_dual_tb.sv running sw/cpu/dual.S from the BIOS slot). Four runs: the cache off
# and on, each with i_ce_sys every other clock and memory answering at once, and with
# random i_ce_sys gaps (CE_GAP 3) and memory latency (LAT 7). Then (Gate 3 step 4) the
# same two cache settings with the memories in the DDR model behind ss_ddr (+DDR=1), at
# the HP0 latency in fabric clocks (SS_DDR_RLAT to the first beat, SS_DDR_RGAP between
# beats, SS_DDR_WLAT for a write's response; the board's numbers, measured by the HP0
# probe on 2026-12-16), plus 0 to SS_DDR_JITTER more at random.
SS_DUAL_DIR    := obj_ss_dual
SS_DDR_RLAT    ?= 14
SS_DDR_RGAP    ?= 1
SS_DDR_WLAT    ?= 8
SS_DDR_JITTER  ?= 4
SS_DDR_ARGS     = +DDR=1 +DDR_RLAT=$(SS_DDR_RLAT) +DDR_RGAP=$(SS_DDR_RGAP) \
                  +DDR_WLAT=$(SS_DDR_WLAT) +DDR_JITTER=$(SS_DDR_JITTER)

ss_dual:
	mkdir -p $(SS_DUAL_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py dual --out $(SS_DUAL_DIR)/dual.hex \
	    --build $(SS_DUAL_DIR)/programs --cross $(SH_CROSS)
	$(VERILATOR) --binary --sv --timing --top-module ss_dual_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_DUAL_DIR)/sim -o Vss_dual_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv $(SS_HVL_DIRECTORY)/ss_dual_tb.sv
	cd $(SS_DUAL_DIR) && for c in 0 1; do \
	    sim/Vss_dual_tb +ROM=dual.hex +CACHE=$$c || exit 1; \
	    sim/Vss_dual_tb +ROM=dual.hex +CACHE=$$c +CE_GAP=3 +LAT=7 +verilator+seed+$$((7 + c)) || exit 1; \
	done
	cd $(SS_DUAL_DIR) && for c in 0 1; do \
	    sim/Vss_dual_tb +ROM=dual.hex +CACHE=$$c +CE_GAP=3 $(SS_DDR_ARGS) +verilator+seed+$$((17 + c)) || exit 1; \
	done

# Gate 3 step 5 (doc/SS_GATE3.md): the user's BIOS on the whole top (hvl/ss_bios_tb.sv),
# its memories in the DDR model at the board's latency, the clock enables at the
# ZedBoard's rates. BIOS=<path> is a raw 512 KB dump, read where it is and never copied
# into the tree. Passes when the master writes a VDP2 register and the slave, started by
# SSHON, fetches; BIOS_ARGS adds plusargs (+TIMEOUT=, +PROGRESS=, +TRACE=1).
# Then (Gate 5 step 6) the frame VDP2 shows after V-blank SS_BIOS_VB, 200 by default, must
# equal vdp2_ref.py's picture of its state; what that state uses beyond the model is
# listed. SS_BIOS_VB=0 leaves this out: the run then ends at the menu loop.
SS_BIOS_DIR := obj_ss_bios
BIOS        ?=
BIOS_ARGS   ?=
SS_BIOS_VB  ?= 200

bios_check:
	@test -n "$(BIOS)" || { echo "make bios_check BIOS=<path to a 512 KB Saturn BIOS>"; exit 1; }
	mkdir -p $(SS_BIOS_DIR)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ss_bios_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_BIOS_DIR)/sim -o Vss_bios_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_hp_model.sv $(SS_HVL_DIRECTORY)/ss_bios_tb.sv
	cd $(SS_BIOS_DIR) && sim/Vss_bios_tb +BIOS="$(abspath $(BIOS))" $(SS_DDR_ARGS) \
	    $(BIOS_ARGS) +VDP2_VB=$(SS_BIOS_VB) $(if $(filter-out 0,$(SS_BIOS_VB)),+TIMEOUT=400000000)
	$(if $(filter-out 0,$(SS_BIOS_VB)),$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp2_ref.py \
	    $(SS_BIOS_DIR)/vdp2_state.bin --rules --check $(SS_BIOS_DIR)/vdp2_frame.rgb \
	    --sprites $(SS_BIOS_DIR)/vdp1_fb.bin --tvm $$(cat $(SS_BIOS_DIR)/vdp1_tvm.txt))
	$(if $(filter-out 0,$(SS_BIOS_VB)),$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp1_ref.py \
	    $(SS_BIOS_DIR)/vdp1_state.bin --erase --list --out $(SS_BIOS_DIR)/vdp1_model_fb.bin \
	    --check $(SS_BIOS_DIR)/vdp1_fb.bin && \
	    $(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp2_ref.py $(SS_BIOS_DIR)/vdp2_state.bin \
	    --check $(SS_BIOS_DIR)/vdp2_frame.rgb --sprites $(SS_BIOS_DIR)/vdp1_model_fb.bin \
	    --tvm $$(cat $(SS_BIOS_DIR)/vdp1_tvm.txt))

# Gate 9 step 2 (doc/SS_GATE9.md): the BIOS with a pad on port 1. Down is pressed at
# V-blanks 210 and 230 (six frames each); bios_check's frame at V-blank 260, equal to both
# models' pictures, must then be BIOS_PAD_CRC: the language screen's highlight two rows
# down (Italiano). The CRCs are of the US BIOS 1.01a. Before Gate 7 (the 68000 stopped at
# its first cycle) it was E2D88E2F; with no press 9AE18355, English, one of the 25 frames
# the board shows, and with one press 6EC8B1E8, Francais. Since Gate 7 step 1 the sound
# driver runs and the menu's animation reaches V-blank 260 at another phase: DDF45C54, still
# Italiano with "Messages will be in Italian" (seen on the saved frame, 2026-12-23).
BIOS_PAD_CRC ?= 495BAA7A
bios_pad:
	$(MAKE) bios_check SS_BIOS_VB=260 SS_BIOS_DIR=obj_ss_bios_pad \
	    BIOS_ARGS="+PAD1=1 +PRESS0=210:2000 +PRESS1=216:0 +PRESS2=230:2000 +PRESS3=236:0"
	@crc=$$($(PYTHON) $(SS_DIRECTORY)/sw/tools/crc32.py obj_ss_bios_pad/vdp2_frame.rgb); \
	    if [ "$$crc" = "$(BIOS_PAD_CRC)" ]; then echo "bios_pad: PASS, frame $$crc after two Down presses"; \
	    else echo "bios_pad: FAIL, frame $$crc, want $(BIOS_PAD_CRC)"; exit 1; fi

# Gate 3 step 2 (doc/SS_GATE3.md): the SMPC's commands. ss_smpc_tb (in verilator_all)
# checks the SMPC alone; ss_smpc runs sw/cpu/smpc.S on the whole top
# (hvl/ss_smpc_sys_tb.sv, SYSRES and CKCHG shortened to 2000 SMPC clocks), with i_ce_sys
# every other clock and memory answering at once, then with random gaps and latency.
SS_SMPC_DIR := obj_ss_smpc

ss_smpc:
	mkdir -p $(SS_SMPC_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py smpc --out $(SS_SMPC_DIR)/smpc.hex \
	    --build $(SS_SMPC_DIR)/programs --cross $(SH_CROSS)
	$(VERILATOR) --binary --sv --timing --top-module ss_smpc_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_SMPC_DIR)/sim -o Vss_smpc_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_smpc_sys_tb.sv
	cd $(SS_SMPC_DIR) && sim/Vss_smpc_sys_tb +ROM=smpc.hex && \
	    sim/Vss_smpc_sys_tb +ROM=smpc.hex +CE_GAP=3 +LAT=7 +verilator+seed+11

# Gate 3 step 3 (doc/SS_GATE3.md): the device registers. ss_cdblock_tb (in
# verilator_all) checks the CD block alone; ss_devregs runs sw/cpu/devregs.S on the
# whole top (hvl/ss_devregs_tb.sv, the CD block's report and command times shortened),
# with i_ce_sys every other clock and memory answering at once, then with random gaps
# and latency.
SS_DEVREGS_DIR := obj_ss_devregs
ss_devregs:
	mkdir -p $(SS_DEVREGS_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py devregs --out $(SS_DEVREGS_DIR)/devregs.hex \
	    --build $(SS_DEVREGS_DIR)/programs --cross $(SH_CROSS)
	$(VERILATOR) --binary --sv --timing --top-module ss_devregs_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_DEVREGS_DIR)/sim -o Vss_devregs_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_devregs_tb.sv
	cd $(SS_DEVREGS_DIR) && sim/Vss_devregs_tb +ROM=devregs.hex && \
	    sim/Vss_devregs_tb +ROM=devregs.hex +CE_GAP=3 +LAT=7 +verilator+seed+13

# Gate 4 step 4 (doc/SS_GATE4.md): the SCU's DMA from the master on the whole top:
# sw/cpu/scu.S in the BIOS slot of hvl/ss_scu_sys_tb.sv, direct and indirect transfers
# between WRAM-H, VDP1's VRAM, sound RAM and the cartridge, with their end interrupts.
SS_SCU_DMA_DIR := obj_ss_scu_dma
scu_dma:
	mkdir -p $(SS_SCU_DMA_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py scu --out $(SS_SCU_DMA_DIR)/scu.hex \
	    --build $(SS_SCU_DMA_DIR)/programs --cross $(SH_CROSS)
	$(VERILATOR) --binary --sv --timing --top-module ss_scu_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_SCU_DMA_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_SCU_DMA_DIR) && sim/Vss_scu_sys_tb +ROM=scu.hex && \
	    sim/Vss_scu_sys_tb +ROM=scu.hex +CE_GAP=3 +LAT=7 +verilator+seed+13

# Gate 7 step 1 (doc/SS_GATE7.md): the sound CPU. sw/snd/snd_test.s (the 68000's own
# test, assembled with vasm) is attached to sw/cpu/snd.S at H'4000 of the BIOS slot; the
# master copies it to sound RAM, starts the 68000 with SNDON, checks what it wrote, then
# SNDOFF and SNDON again; on hvl/ss_scu_sys_tb.sv, with sound RAM answering at once and
# then after 0 to +SLAT clocks.
SS_SND_DIR := obj_ss_snd
VASM       ?= $(firstword $(wildcard $(IADTM_IP_DIRECTORY)/units/cpu/mot_68000/sw/tools/vasm/vasmm68k_mot) \
                $(IADTM_IP_DIRECTORY)/units/cpu/mot_68000/sw/bin/vasm)
snd_cpu:
	mkdir -p $(SS_SND_DIR)
	$(VASM) -Fbin -m68000 -no-opt -quiet -o $(SS_SND_DIR)/snd_test.bin \
	    $(SS_DIRECTORY)/sw/snd/snd_test.s
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py snd --out $(SS_SND_DIR)/snd.hex \
	    --build $(SS_SND_DIR)/programs --cross $(SH_CROSS) \
	    --attach $(SS_SND_DIR)/snd_test.bin@4000
	$(VERILATOR) --binary --sv --timing --top-module ss_scu_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_SND_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_SND_DIR) && sim/Vss_scu_sys_tb +ROM=snd.hex +SND=1 && \
	    sim/Vss_scu_sys_tb +ROM=snd.hex +SND=1 +CE_GAP=3 +LAT=7 +SLAT=9 +verilator+seed+17

# Gate 7 steps 3 to 5 (doc/SS_GATE7.md): the slots, the LFO, FM, noise, the mixer and
# the DSP. sw/snd/snd_pcm.s plays (started by sw/cpu/snd_pcm.S), with the DSP programs
# of sw/tools/scsp_dsp_prog.py; the bench (built with the DSP on) logs the SCSP's samples,
# the register writes, EXTS and the DSP's sound RAM reads, and sw/tools/scsp_ref.py
# computes the same samples: they must be equal, every one, and so must the DSP's
# reads, what it wrote to sound RAM and its TEMP, MEMS and EFREG. Sound RAM at once,
# then with latency, then as on the ZedBoard (Gate 7 step 6): through its cache
# (ss_smem_axi) to a DDR model at the board's latency, a sample every 1298 clocks.
SS_PCM_DIR := obj_ss_pcm
scsp_samples:
	mkdir -p $(SS_PCM_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/scsp_dsp_prog.py $(SS_PCM_DIR)/snd_dsp.inc
	$(VASM) -Fbin -m68000 -no-opt -quiet -I$(SS_PCM_DIR) -o $(SS_PCM_DIR)/snd_pcm.bin \
	    $(SS_DIRECTORY)/sw/snd/snd_pcm.s
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py snd_pcm --out $(SS_PCM_DIR)/snd_pcm.hex \
	    --build $(SS_PCM_DIR)/programs --cross $(SH_CROSS) \
	    --attach $(SS_PCM_DIR)/snd_pcm.bin@4000
	$(VERILATOR) --binary --sv --timing --top-module ss_scu_sys_tb -GSCSP_DSP=1 \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_PCM_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_PCM_DIR) && sim/Vss_scu_sys_tb +ROM=snd_pcm.hex +SND=3 +TIMEOUT=400000000 \
	    +PCMLOG=pcm0.log +PCMSTK=stk0.txt +PCMRAM=ram0.bin +PCMDSP=dsp0.txt
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/scsp_ref.py $(SS_PCM_DIR)/pcm0.log $(SS_PCM_DIR)/ram0.bin \
	    --stack $(SS_PCM_DIR)/stk0.txt --dsp $(SS_PCM_DIR)/dsp0.txt
	cd $(SS_PCM_DIR) && sim/Vss_scu_sys_tb +ROM=snd_pcm.hex +SND=3 +TIMEOUT=400000000 \
	    +CE_GAP=3 +LAT=7 +SLAT=9 +verilator+seed+23 \
	    +PCMLOG=pcm1.log +PCMSTK=stk1.txt +PCMRAM=ram1.bin +PCMDSP=dsp1.txt
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/scsp_ref.py $(SS_PCM_DIR)/pcm1.log $(SS_PCM_DIR)/ram1.bin \
	    --stack $(SS_PCM_DIR)/stk1.txt --dsp $(SS_PCM_DIR)/dsp1.txt
	cd $(SS_PCM_DIR) && sim/Vss_scu_sys_tb +ROM=snd_pcm.hex +SND=3 +TIMEOUT=400000000 \
	    +SCACHE=1 +SFRAME=1298 +verilator+seed+5 \
	    +PCMLOG=pcm2.log +PCMSTK=stk2.txt +PCMRAM=ram2.bin +PCMDSP=dsp2.txt
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/scsp_ref.py $(SS_PCM_DIR)/pcm2.log $(SS_PCM_DIR)/ram2.bin \
	    --stack $(SS_PCM_DIR)/stk2.txt --dsp $(SS_PCM_DIR)/dsp2.txt

# Gate 7 step 6 (doc/SS_GATE7.md): the board's test tones, sw/snd/snd_tone.s started by
# sw/cpu/snd_pcm.S, at the board's sample (1298 clocks) with sound RAM through the board's
# cache (+SCACHE). The scale's eight notes (about 3.3 s): every sample against our model, and
# each note's pitch (sw/tools/scsp_tone_check.py).
SS_TONE_DIR := obj_ss_tone
scsp_tone:
	mkdir -p $(SS_TONE_DIR)
	$(VASM) -Fbin -m68000 -no-opt -quiet -o $(SS_TONE_DIR)/snd_tone.bin \
	    $(SS_DIRECTORY)/sw/snd/snd_tone.s
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py snd_pcm --out $(SS_TONE_DIR)/tone.hex \
	    --build $(SS_TONE_DIR)/programs --cross $(SH_CROSS) \
	    --attach $(SS_TONE_DIR)/snd_tone.bin@4000
	$(VERILATOR) --binary --sv --timing --top-module ss_scu_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_TONE_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_TONE_DIR) && sim/Vss_scu_sys_tb +ROM=tone.hex +SND=3 +TIMEOUT=400000000 \
	    +SCACHE=1 +SFRAME=1298 +AFTER=192000000 \
	    +PCMLOG=tone.log +PCMSTK=stk.txt +PCMRAM=ram.bin +PCMDSP=dsp.txt
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/scsp_ref.py $(SS_TONE_DIR)/tone.log $(SS_TONE_DIR)/ram.bin \
	    --stack $(SS_TONE_DIR)/stk.txt
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/scsp_tone_check.py $(SS_TONE_DIR)/tone.log

# Gate 7 step 2 (doc/SS_GATE7.md): the SCSP's timers, interrupts and DMA. sw/snd/snd_irq.s
# (the 68000's checks) attached to sw/cpu/snd_irq.S as for snd_cpu; the bench times each
# timer request (+SND=2). Sound RAM at once, then with latency.
SS_SND_IRQ_DIR := obj_ss_snd_irq
snd_irq:
	mkdir -p $(SS_SND_IRQ_DIR)
	$(VASM) -Fbin -m68000 -no-opt -quiet -o $(SS_SND_IRQ_DIR)/snd_irq.bin \
	    $(SS_DIRECTORY)/sw/snd/snd_irq.s
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py snd_irq --out $(SS_SND_IRQ_DIR)/snd_irq.hex \
	    --build $(SS_SND_IRQ_DIR)/programs --cross $(SH_CROSS) \
	    --attach $(SS_SND_IRQ_DIR)/snd_irq.bin@4000
	$(VERILATOR) --binary --sv --timing --top-module ss_scu_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_SND_IRQ_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_SND_IRQ_DIR) && sim/Vss_scu_sys_tb +ROM=snd_irq.hex +SND=2 +TIMEOUT=200000000 && \
	    sim/Vss_scu_sys_tb +ROM=snd_irq.hex +SND=2 +TIMEOUT=200000000 +CE_GAP=3 +LAT=7 +SLAT=9 \
	    +verilator+seed+19

# Gate 5 step 6 (doc/SS_GATE5.md): sw/cpu/vdp2.S on the whole top, four VDP2 pictures set
# up by the SH-2 and the SCU's DMA; each frame compared with the reference model's.
SS_VDP2_FRAMES_DIR := obj_ss_vdp2_frames
vdp2_frames:
	mkdir -p $(SS_VDP2_FRAMES_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py vdp2 --out $(SS_VDP2_FRAMES_DIR)/vdp2.hex \
	    --bin $(SS_VDP2_FRAMES_DIR)/vdp2.bin --build $(SS_VDP2_FRAMES_DIR)/programs --cross $(SH_CROSS)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ss_scu_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_VDP2_FRAMES_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_VDP2_FRAMES_DIR) && sim/Vss_scu_sys_tb +ROM=vdp2.hex +FRAMES=4 +DOT=8 +STAY=2 \
	    +TIMEOUT=100000000
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp2_frames.py $(SS_VDP2_FRAMES_DIR)/programs/vdp2.elf \
	    --image $(SS_VDP2_FRAMES_DIR)/vdp2.bin --nm $(SH_CROSS)nm --check $(SS_VDP2_FRAMES_DIR)

# Gate 8 step 7 (doc/SS_GATE8.md): the same for its features (sw/cpu/vdp2b.S)
SS_VDP2B_FRAMES_DIR := obj_ss_vdp2b_frames
vdp2b_frames:
	mkdir -p $(SS_VDP2B_FRAMES_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py vdp2b --out $(SS_VDP2B_FRAMES_DIR)/vdp2b.hex \
	    --bin $(SS_VDP2B_FRAMES_DIR)/vdp2b.bin --build $(SS_VDP2B_FRAMES_DIR)/programs --cross $(SH_CROSS)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ss_scu_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_VDP2B_FRAMES_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_VDP2B_FRAMES_DIR) && sim/Vss_scu_sys_tb +ROM=vdp2b.hex +FRAMES=6 +DOT=8 +STAY=2 \
	    +TIMEOUT=200000000
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp2_frames.py $(SS_VDP2B_FRAMES_DIR)/programs/vdp2b.elf \
	    --image $(SS_VDP2B_FRAMES_DIR)/vdp2b.bin --nm $(SH_CROSS)nm --check $(SS_VDP2B_FRAMES_DIR)

# Gate 6 step 7 (doc/SS_GATE6.md): sw/cpu/vdp1.S on the whole top, four pictures drawn by
# VDP1 and shown as VDP2's sprite layer; each frame compared with both reference models'.
SS_VDP1_FRAMES_DIR := obj_ss_vdp1_frames
vdp1_frames:
	mkdir -p $(SS_VDP1_FRAMES_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py vdp1 --out $(SS_VDP1_FRAMES_DIR)/vdp1.hex \
	    --bin $(SS_VDP1_FRAMES_DIR)/vdp1.bin --build $(SS_VDP1_FRAMES_DIR)/programs --cross $(SH_CROSS)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ss_scu_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_VDP1_FRAMES_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_VDP1_FRAMES_DIR) && sim/Vss_scu_sys_tb +ROM=vdp1.hex +FRAMES=4 +DOT=8 +STAY=2 \
	    +TIMEOUT=400000000
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp1_frames.py $(SS_VDP1_FRAMES_DIR)/programs/vdp1.elf \
	    --image $(SS_VDP1_FRAMES_DIR)/vdp1.bin --nm $(SH_CROSS)nm --check $(SS_VDP1_FRAMES_DIR)

# Gate 8 step 7 (doc/SS_GATE8.md): the same for its sprite features (sw/cpu/vdp1b.S)
SS_VDP1B_FRAMES_DIR := obj_ss_vdp1b_frames
vdp1b_frames:
	mkdir -p $(SS_VDP1B_FRAMES_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_ss_rom.py vdp1b --out $(SS_VDP1B_FRAMES_DIR)/vdp1b.hex \
	    --bin $(SS_VDP1B_FRAMES_DIR)/vdp1b.bin --build $(SS_VDP1B_FRAMES_DIR)/programs --cross $(SH_CROSS)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ss_scu_sys_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir $(SS_VDP1B_FRAMES_DIR)/sim -o Vss_scu_sys_tb \
	    $(VERILOG_HDL_FILES) $(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	    $(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv $(SS_HVL_DIRECTORY)/ss_scu_sys_tb.sv
	cd $(SS_VDP1B_FRAMES_DIR) && sim/Vss_scu_sys_tb +ROM=vdp1b.hex +FRAMES=4 +DOT=8 +STAY=2 \
	    +TIMEOUT=400000000
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp1_frames.py $(SS_VDP1B_FRAMES_DIR)/programs/vdp1b.elf \
	    --image $(SS_VDP1B_FRAMES_DIR)/vdp1b.bin --nm $(SH_CROSS)nm --check $(SS_VDP1B_FRAMES_DIR)

# Gate 4 step 5 (doc/SS_GATE4.md): the SCU DSP's reference model and assembler, written
# from the SCU manual, checked against the manual's sample programs and directed tests.
scu_dsp_ref:
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/scu_dsp_ref_test.py

# Gate 4 step 6 (doc/SS_GATE4.md): the SCU DSP in RTL (hdl/ss_scu_dsp.sv) against the
# reference model: directed and random programs run on hvl/ss_scu_dsp_tb.sv and on
# sw/tools/scu_dsp_ref.py, the traces compared after every instruction
# (sw/tools/run_scu_dsp_trace.py); once with i_ce every clock and memory that answers at
# once, once with idle clocks and wait states.
SCU_DSP_TRACE_DIR   := obj_ss_scu_dsp
SCU_DSP_TRACE_SEEDS ?= 1-300
SCU_DSP_TRACE_LENGTH ?= 1500
scu_dsp_trace:
	mkdir -p $(SCU_DSP_TRACE_DIR)
	$(VERILATOR) --binary --sv --timing --top-module ss_scu_dsp_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    --Mdir $(SCU_DSP_TRACE_DIR)/sim -o Vss_scu_dsp_tb \
	    $(SS_HDL_DIRECTORY)/ss_scu_dsp.sv $(SS_HVL_DIRECTORY)/ss_scu_dsp_tb.sv
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/run_scu_dsp_trace.py \
	    --sim $(SCU_DSP_TRACE_DIR)/sim/Vss_scu_dsp_tb --build $(SCU_DSP_TRACE_DIR)/stim \
	    --seeds $(SCU_DSP_TRACE_SEEDS) --length $(SCU_DSP_TRACE_LENGTH)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/run_scu_dsp_trace.py \
	    --sim $(SCU_DSP_TRACE_DIR)/sim/Vss_scu_dsp_tb --build $(SCU_DSP_TRACE_DIR)/stim \
	    --seeds $(SCU_DSP_TRACE_SEEDS) --length $(SCU_DSP_TRACE_LENGTH) --ce-gap 3 --lat 7

# Gate 2 board smoke test: one hit_sh2 on the ZedBoard (syn/ss_sh2_zedboard.sv), 57.23
# MHz with i_ce every other clock, running eight directed programs from block RAM; the
# LEDs show the results. sh2_board_rom assembles the programs into the ROM image;
# sh2_board_sim runs one round of them on the system in Verilator
# (hvl/ss_sh2_board_tb.sv); sh2_board_bit builds the bitstream (written only if timing
# is met); sh2_board_program loads it over JTAG.
SH2_BOARD_DIR      := obj_sh2_board
SH2_BOARD_ROM      := $(SH2_BOARD_DIR)/ss_sh2_board_rom.hex
SH2_BOARD_SOURCES  := $(HIT_SH2_SOURCES) $(SS_DIRECTORY)/syn/ss_sh2_board_sys.sv
SH2_BOARD_HW_URL   ?= localhost:3121

sh2_board_rom:
	mkdir -p $(SH2_BOARD_DIR) $(CDB_PROBE_DIR)
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/mk_sh2_board_rom.py --out $(SH2_BOARD_ROM) \
	    --build $(SH2_BOARD_DIR)/programs --cross $(SH_CROSS)

sh2_board_sim: sh2_board_rom
	$(VERILATOR) --binary --sv --timing --top-module ss_sh2_board_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    --Mdir $(SH2_BOARD_DIR)/sim -o Vss_sh2_board_tb \
	    $(SH2_BOARD_SOURCES) $(SS_HVL_DIRECTORY)/ss_sh2_board_tb.sv
	cd $(SH2_BOARD_DIR) && sim/Vss_sh2_board_tb

sh2_board_bit: sh2_board_rom
	@test -x "$(XILINX_SYNTH_VIVADO)" || { echo "sh2_board_bit: Vivado not found" >&2; exit 1; }
	printf '%s\n' $(SH2_BOARD_SOURCES) $(SS_DIRECTORY)/syn/ss_sh2_zedboard.sv \
	    > $(SH2_BOARD_DIR)/sources.f
	: > $(SH2_BOARD_DIR)/includes.f
	cd $(SH2_BOARD_DIR) && XILINX_IMPL_BIT=1 $(XILINX_SYNTH_VIVADO) -mode batch -nojournal \
	    -notrace -log ss_sh2_zedboard.log -source $(IADTM_IP_DIRECTORY)/tools/run_xilinx_impl.tcl \
	    -tclargs ss_sh2_zedboard $(SH2_FIT_PART) sources.f includes.f \
	    $(SS_DIRECTORY)/syn/ss_sh2_zedboard.xdc XILINX_VIVADO
	@grep -E "Slice LUTs|Slice Registers|DSPs|Block RAM Tile" \
	    $(SH2_BOARD_DIR)/ss_sh2_zedboard_utilization.rpt | head -8

sh2_board_program:
	@test -x "$(XILINX_SYNTH_VIVADO)" || { echo "sh2_board_program: Vivado not found" >&2; exit 1; }
	cd $(SH2_BOARD_DIR) && $(XILINX_SYNTH_VIVADO) -mode batch -nojournal -notrace \
	    -log program.log -source $(IADTM_IP_DIRECTORY)/tools/run_xilinx_program.tcl \
	    -tclargs ss_sh2_zedboard.bit $(SH2_FIT_PART) $(SH2_BOARD_HW_URL)

# Gate 5 step 1 (doc/SS_GATE5.md): VDP2's reference model against pictures worked out by
# hand from the manual (sw/tools/vdp2_ref_test.py).
vdp2_ref:
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp2_ref_test.py

# Gate 6 step 1 (doc/SS_GATE6.md): VDP1's reference model against the manual's figures and
# command lists worked out by hand; the sprite layer's checks are in vdp2_ref.
vdp1_ref:
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp1_ref_test.py

# Gate 5 steps 3 on (doc/SS_GATE5.md) and Gate 6 step 6 (the sprite layer, from VDP1
# framebuffers of the scenes): whole frames of ss_vdp2 against vdp2_ref.py's
# pictures of the same states, in VDP2_PARTS simulations at once. VDP2_STATE=<file> adds a
# saved state, such as the BIOS's (never stored here).
VDP2_STEP   ?= 13
VDP2_RANDOM ?= 120
VDP2_SEED   ?= 2
VDP2_PARTS  ?= 4
VDP2_OBJ    := $(SS_DIRECTORY)/obj_dir_vdp2_scenes
VDP2_HDL    := $(addprefix $(SS_DIRECTORY)/hdl/,ss_vdp2_pkg.sv ss_regfile.sv ss_vdp2_mem.sv ss_vdp2_rdot.sv ss_vdp2_rot.sv ss_vdp2_scroll.sv ss_vdp2.sv)
vdp2_scenes:
	mkdir -p $(VDP2_OBJ)/scenes
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp2_scenes.py $(VDP2_OBJ)/scenes --step $(VDP2_STEP) \
	    --random $(VDP2_RANDOM) --seed $(VDP2_SEED) --jobs $(VDP2_PARTS) $(addprefix --state ,$(VDP2_STATE)) $(VDP2_ARGS)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ss_vdp2_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    -I$(SS_DIRECTORY)/hdl --Mdir $(VDP2_OBJ) -o ss_vdp2_tb \
	    $(VDP2_HDL) $(SS_DIRECTORY)/hvl/ss_vdp2_tb.sv > $(VDP2_OBJ)/build.log 2>&1 \
	    || { grep -m10 '%Error' $(VDP2_OBJ)/build.log; exit 1; }
	rc=0; pids=""; \
	for p in $$(seq 0 $$(($(VDP2_PARTS) - 1))); do \
	    $(VDP2_OBJ)/ss_vdp2_tb +DIR=$(VDP2_OBJ)/scenes +PART=$$p +PARTS=$(VDP2_PARTS) \
	        +verilator+seed+$$((p + 1)) > $(VDP2_OBJ)/part$$p.log 2>&1 & pids="$$pids $$!"; \
	done; \
	for p in $$pids; do wait $$p || rc=1; done; \
	for p in $$(seq 0 $$(($(VDP2_PARTS) - 1))); do \
	    grep -hE 'FAIL|check|PASS' $(VDP2_OBJ)/part$$p.log; done; exit $$rc

# Gate 6 step 2 on (doc/SS_GATE6.md): ss_vdp1 on its DDR port against vdp1_ref.py, at the
# expected latency, with random gaps, and with a slow memory, the three at once.
VDP1_WALKS  ?= 300
VDP1_ERASES ?= 60
VDP1_DRAWS  ?= 100
VDP1_SEED   ?= 1
VDP1_OBJ    := $(SS_DIRECTORY)/obj_dir_vdp1_scenes
VDP1_HDL    := $(addprefix $(SS_DIRECTORY)/hdl/,ss_regfile.sv ss_v1_axi.sv ss_vdp1_mem.sv ss_vdp1_fbram.sv \
                 ss_vdp1_erase.sv ss_vdp1_disp.sv ss_vdp1_cmd.sv ss_vdp1_line.sv ss_vdp1_plot.sv \
                 ss_vdp1_pick.sv ss_vdp1_ramp.sv ss_vdp1_tex.sv ss_vdp1_draw.sv ss_vdp1.sv)
vdp1_scenes:
	mkdir -p $(VDP1_OBJ)/scenes
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/vdp1_scenes.py $(VDP1_OBJ)/scenes --walks $(VDP1_WALKS) \
	    --erases $(VDP1_ERASES) --draws $(VDP1_DRAWS) --seed $(VDP1_SEED)
	$(VERILATOR) --binary --sv --timing -O3 --top-module ss_vdp1_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
	    -I$(SS_DIRECTORY)/hdl --Mdir $(VDP1_OBJ) -o ss_vdp1_tb $(VDP1_HDL) \
	    $(SS_DIRECTORY)/hvl/ss_axi_hp_model.sv $(SS_DIRECTORY)/hvl/ss_vdp1_tb.sv \
	    > $(VDP1_OBJ)/build.log 2>&1 || { grep -m10 '%Error' $(VDP1_OBJ)/build.log; exit 1; }
	rc=0; pids=""; run() { n=$$1; shift; $(VDP1_OBJ)/ss_vdp1_tb +DIR=$(VDP1_OBJ)/scenes "$$@" \
	        +verilator+seed+$$n > $(VDP1_OBJ)/run$$n.log 2>&1 & pids="$$pids $$!"; }; \
	run 1; run 2 +HP_JITTER=6; run 3 +HP_RLAT=60 +HP_WLAT=40 +HP_JITTER=25; \
	for p in $$pids; do wait $$p || rc=1; done; \
	for n in 1 2 3; do grep -hE 'FAIL|check' $(VDP1_OBJ)/run$$n.log; \
	    grep -h '^PASS' $(VDP1_OBJ)/run$$n.log || rc=1; done; exit $$rc

.PHONY: help sim disc_test cdblock_test snd_cpu snd_irq scsp_samples scsp_tone vdp1_ref vdp1_scenes vdp2_ref vdp2_scenes top_lint ss_dual bios_check bios_pad cdb_probe cdb_probe_screen scu_probe ss_smpc ss_devregs scu_dma vdp2_frames vdp2b_frames vdp1_frames vdp1b_frames scu_dsp_ref scu_dsp_trace sh2_trace_build sh2_trace sh2_trace_fast sh2_trace_greek sh2_trace_wbuf sh2_trace_ce sh2_timing sh2_fit sh2_pair_fit sh2_board_rom sh2_board_sim sh2_board_bit sh2_board_program verilator_compile_for_simulation verilator_all questa_all clean

# Gate 3 step 6: the CD block probe (sw/cdb_probe), run on the user's Saturn. cdb_probe
# builds cdb_probe.bin for H'0600_4000 with sh-elf GCC; cdb_probe_screen checks its
# screen code on the host and writes the pages as PGM images.
CDB_PROBE_DIR  := obj_cdb_probe
CDB_PROBE_SRC  := $(SS_DIRECTORY)/sw/cdb_probe
CDB_PROBE_CFLAGS := -m2 -mb -O2 -std=c11 -Wall -Wextra -ffreestanding -fno-builtin \
                    -fno-tree-loop-distribute-patterns -nostdlib

cdb_probe:
	mkdir -p $(CDB_PROBE_DIR)
	$(PYTHON) $(CDB_PROBE_SRC)/mk_font.py | cmp -s - $(CDB_PROBE_SRC)/cdb_font.h || \
	    { echo "cdb_probe: cdb_font.h is stale; run mk_font.py" >&2; exit 1; }
	$(SH_CROSS)gcc $(CDB_PROBE_CFLAGS) -T $(CDB_PROBE_SRC)/cdb_probe.ld \
	    -o $(CDB_PROBE_DIR)/cdb_probe.elf $(CDB_PROBE_SRC)/crt0.S \
	    $(CDB_PROBE_SRC)/cdb_probe.c $(CDB_PROBE_SRC)/cdb_screen.c -lgcc
	$(SH_CROSS)objcopy -O binary $(CDB_PROBE_DIR)/cdb_probe.elf $(CDB_PROBE_DIR)/cdb_probe.bin
	$(SH_CROSS)nm -n $(CDB_PROBE_DIR)/cdb_probe.elf | grep -E " (_start|_main|__bss_end)$$"

cdb_probe_screen:
	mkdir -p $(CDB_PROBE_DIR)
	cc -std=c11 -Wall -Wextra -O2 -o $(CDB_PROBE_DIR)/screen_check \
	    $(CDB_PROBE_SRC)/screen_check.c $(CDB_PROBE_SRC)/cdb_screen.c
	$(CDB_PROBE_DIR)/screen_check $(CDB_PROBE_DIR)

# Gate 4 step 7: the SCU probe (sw/scu_probe), run on the user's Saturn for decisions
# D, G, H and I. mk_scu_probe.py assembles its DSP programs and writes the model's
# predictions (scu_probe_dsp.h, and scu_probe_expect.txt to read the screen against);
# scu_probe builds scu_probe.bin for H'0600_4000 with sh-elf GCC.
SCU_PROBE_DIR := obj_scu_probe
SCU_PROBE_SRC := $(SS_DIRECTORY)/sw/scu_probe

scu_probe:
	mkdir -p $(SCU_PROBE_DIR)
	$(PYTHON) $(SCU_PROBE_SRC)/mk_scu_probe.py --header $(SCU_PROBE_DIR)/scu_probe_dsp.h \
	    --listing $(SCU_PROBE_DIR)/scu_probe_expect.txt
	$(SH_CROSS)gcc $(CDB_PROBE_CFLAGS) -I $(SCU_PROBE_DIR) -I $(CDB_PROBE_SRC) \
	    -T $(SCU_PROBE_SRC)/scu_probe.ld -o $(SCU_PROBE_DIR)/scu_probe.elf \
	    $(CDB_PROBE_SRC)/crt0.S $(SCU_PROBE_SRC)/scu_probe.c $(CDB_PROBE_SRC)/cdb_screen.c -lgcc
	$(SH_CROSS)objcopy -O binary $(SCU_PROBE_DIR)/scu_probe.elf $(SCU_PROBE_DIR)/scu_probe.bin
	$(SH_CROSS)nm -n $(SCU_PROBE_DIR)/scu_probe.elf | grep -E " (_start|_main|__bss_end)$$"

help:
	@echo "Targets:"
	@echo "  sim                  - top_lint, sh2_trace, then verilator_all"
	@echo "  sh2_trace            - Gate 1: hit_sh2 against sw/tools/sh2_ref.py (needs sh-elf GCC)"
	@echo "  sh2_trace_fast       - the same with hit_sh2's FAST = 1, as Greek has it"
	@echo "  sh2_trace_greek      - the same with FAST = 1, PAIR = 1 and DMAC = 0, as Greek has it"
	@echo "  sh2_trace_wbuf       - sh2_trace and sh2_trace_ce with WBUF = 1, as the Saturn has it"
	@echo "  sh2_trace_ce         - Gate 2: sh2_trace with idle clocks between i_ce pulses"
	@echo "  sh2_timing           - Gate 1: hit_sh2's cycle counts against sw/tools/sh2_timing.py"
	@echo "  sh2_fit              - Gate 1: hit_sh2 alone, Vivado out of context, XC7Z020"
	@echo "  sh2_pair_fit         - Gate 2: master and slave hit_sh2, out of context, XC7Z020"
	@echo "  ss_dual              - Gate 3: master and slave SH-2 on the C-bus (four runs)"
	@echo "  ss_smpc              - Gate 3: the SMPC's commands from the master, on the whole top"
	@echo "  ss_devregs           - Gate 3: the device registers from the master, on the whole top"
	@echo "  scu_dma              - Gate 4: the SCU's DMA from the master, on the whole top"
	@echo "  scu_dsp_ref          - Gate 4: the SCU DSP's reference model and assembler, checked"
	@echo "  disc_test            - Gate 10: the disc image tool and our test disc (DISC_REAL=<images>)"
	@echo "  cdblock_test         - Gate 10: the CD block's logic in C against its reference model"
	@echo "  vdp2_ref             - Gate 5: VDP2's reference model, checked"
	@echo "  vdp1_ref             - Gate 6: VDP1's reference model, checked"
	@echo "  vdp1_scenes          - Gate 6: VDP1 on its DDR port against that model"
	@echo "  vdp2_scenes          - Gate 5: whole VDP2 frames against that model"
	@echo "  vdp2_frames          - Gate 5: four VDP2 pictures set up by the SH-2, against the model"
	@echo "  vdp2b_frames         - Gate 8: six more, for its features"
	@echo "  vdp1_frames          - Gate 6: four VDP1 pictures drawn for the SH-2, against both models"
	@echo "  vdp1b_frames         - Gate 8: four more, for its sprite features"
	@echo "  scu_dsp_trace        - Gate 4: the SCU DSP in RTL against its reference model"
	@echo "  bios_check BIOS=<f>  - Gate 3: the user's BIOS on the whole top, to its menu loop"
	@echo "  bios_pad BIOS=<f>    - Gate 9: the BIOS's language screen moved by a pad on port 1"
	@echo "  snd_cpu              - Gate 7: the 68000's own test from sound RAM, started by the master"
	@echo "  snd_irq              - Gate 7: the SCSP's timers, interrupts and DMA, both CPUs"
	@echo "  scsp_samples         - Gate 7: the slots, mixer and DSP, every sample against sw/tools/scsp_ref.py"
	@echo "  cdb_probe            - Gate 3: the CD block probe for a real Saturn (needs sh-elf GCC)"
	@echo "  cdb_probe_screen     - Gate 3: the probe's screen code on the host (PGM pages)"
	@echo "  sh2_board_sim        - Gate 2: the ZedBoard smoke test's system, one round, Verilator"
	@echo "  sh2_board_bit        - Gate 2: the ZedBoard smoke test's bitstream (syn/ss_sh2_zedboard.sv)"
	@echo "  sh2_board_program    - Gate 2: load that bitstream over JTAG"
	@echo "  top_lint             - Verilator -Wall lint of the whole ss design"
	@echo "  verilator_all        - Compile and run the benches: $(SS_TOPS)"
	@echo "  questa_all           - The same benches with Questa"
	@echo "  clean                - Remove generated build artifacts"
	@echo ""
	@echo "Builds use VERILATOR_BUILD_JOBS=$(VERILATOR_BUILD_JOBS) C++ jobs."

sim: top_lint sh2_trace verilator_all

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
questa_all: .questa.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -f *_verilator_lint.log *_verilator_compile.log *_verilator_sim.log ss_top_lint.log
	-rm -rf obj_dir obj_dir_* $(SS_DUAL_DIR) $(SS_SMPC_DIR) $(SS_DEVREGS_DIR) $(SH2_FIT_DIR) $(SH2_PAIR_FIT_DIR) $(SH2_BOARD_DIR)
	-rm -f *.vcd
	-rm -rf consoles_ss_work
	-rm -f modelsim.ini transcript consoles_*_vsim.log

#------------------------------------------------------------------------------
# Gate 10 step 1 (doc/SS_GATE10.md): sw/tools/ss_disc_image.py on our own test disc and
# on hand-made CUE sheets. DISC_REAL: images made from real discs, to compare their
# Mode 1 sectors with ours (read in place)
DISC_REAL ?=
disc_test:
	python3 $(SS_DIRECTORY)/sw/tools/ss_disc_test.py $(SS_DIRECTORY)/obj_disc_test $(DISC_REAL)

# Gate 10 step 3: the CD block's logic (sw/cdblock/cdb.c) on the host, with the compiler's
# address and undefined-behaviour checks, against sw/tools/cdb_ref.py: cases by hand and
# CDB_RUNS random command sequences from CDB_SEED on
CDB_RUNS ?= 2000
CDB_SEED ?= 1
cdblock_test:
	mkdir -p $(SS_DIRECTORY)/obj_cdblock
	cc -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -fno-sanitize-recover=all \
	    -o $(SS_DIRECTORY)/obj_cdblock/cdb_host $(SS_DIRECTORY)/sw/cdblock/cdb_host.c
	$(PYTHON) $(SS_DIRECTORY)/sw/tools/cdb_test.py $(SS_DIRECTORY)/obj_cdblock/cdb_host --runs $(CDB_RUNS) --seed $(CDB_SEED)
