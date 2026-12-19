# Author: Kyle D. Gilsdorf
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME       := cpu
UNIT_NAME     := huc_6280
TOP_NAME      := huc6280
LIBRELANE_TOP      := huc6280
LIBRELANE_CLOCK_PORT := i_clk

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/huc_6280_filelist.mk)

GATE10_LIBERTY ?= /usr/share/qflow/tech/osu018/osu018_stdcells.lib
GATE10_YOSYS   ?= $(shell which yosys 2>/dev/null)
GATE10_SV2V    ?= $(firstword $(wildcard /NAS/tools/sv2v/bin/sv2v) $(SV2V))
GATE10_OPENSTA ?= $(shell which sta 2>/dev/null)

TOPS              := $(sort $(HUC_6280_TOPS))
# The gate benches have their own file lists, so verilator_all runs the gates rather
# than building TOPS (VER-059). gate10 (lint, OSU018 synthesis and timing) is left
# out: it needs Yosys and OpenSTA and is not a simulation.
VERILATOR_ALL_TARGETS := gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9 gate11 gate12 gate13
verilator_all: $(VERILATOR_ALL_TARGETS)
# questa_all runs the same gate benches in Questa (SIM=questa) instead of building
# TOPS, whose huc6280_tb does not exist (VER-061). Left out: gate3_check (a Verilator
# lint) and gate3_regression, whose runner drives a Verilator binary.
QUESTA_GATES       := gate1 gate2 gate3_smoke gate4 gate5 gate6 gate7 gate8 gate9_functional \
                      gate11 gate12 gate13
QUESTA_ALL_TARGETS := questa_gates
questa_gates:
	$(MAKE) --no-print-directory SIM=questa $(QUESTA_GATES)
.PHONY: questa_gates
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

MOS_HDL  := ../mos_6502/hdl

# Each gate bench is built with Verilator into obj_dir_<bench>/ (git ignores
# obj_dir_*) and run directly, with the same plusargs as before. With SIM=questa the
# same recipes compile each bench into its own Questa library, qs_work_<bench>, and run
# it in vsim, failing on a Questa error or fatal (questa_all, VER-061).
# $(call vl_build,<top module>,<sources>)
ifeq ($(SIM),questa)
vl_build = $(VLIB) qs_work_$(1) && $(QUESTA_VSIM_ENV) $(VLOG) -64 -sv -work qs_work_$(1) \
	$(call to_win_list,$(2))
vl_bin   = set -o pipefail; $(QUESTA_VSIM_ENV) $(VSIM) -c -work qs_work_$(1) -t ps \
	-do "run -all; quit -f" $(1) | tee qs_$(1).log \
	&& ! $(call sim_log_fails,qs_$(1).log,$(QUESTA_SIM_FAIL_REGEX))
else
vl_build = $(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_BUILD_JOBS) \
	--top-module $(1) --Mdir obj_dir_$(1) -o V$(1) $(2)
vl_bin   = ./obj_dir_$(1)/V$(1)
endif

help:
	@echo "Targets: gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9 gate10 gate11 gate12 gate13"
	@echo "         gate3_check gate3_smoke gate3_regression gate3_klaus_compile gates"

gate1:
	$(call vl_build,huc_6280_regs_tb,\
		hdl/huc_6280_regs.sv \
		hvl/huc_6280_regs_tb.sv)
	$(call vl_bin,huc_6280_regs_tb)

gate2:
	$(call vl_build,huc_6280_decode_tb,\
		$(MOS_HDL)/mos_6502_decoder.sv \
		hdl/huc_6280_decoder.sv \
		hvl/huc_6280_decode_tb.sv)
	$(call vl_bin,huc_6280_decode_tb)

gate3_check:
	$(VERILATOR) --lint-only -sv -Wno-fatal --top-module huc6280 \
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv \
		hdl/huc_6280_timer.sv \
		hdl/huc_6280_psg.sv \
		hdl/huc_6280_gpio.sv \
		hdl/huc6280.sv

gate3_smoke:
	$(call vl_build,huc6280_baseline_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc6280_baseline_tb.sv)
	$(call vl_bin,huc6280_baseline_tb)

gate3_regression_compile:
	$(call vl_build,huc_6280_regression_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc_6280_regression_tb.sv)

gate3_regression: gate3_regression_compile
	python3 ../mos_6502/sw/run_regression.py --no-compile \
		--sim-bin obj_dir_huc_6280_regression_tb/Vhuc_6280_regression_tb \
		--reset-vector 0xFFFE \
		--brk-vector 0xFFF6 \
		--official-only \
		--exclude jmp_ind_page_wrap

gate3: gate3_check gate3_smoke gate3_regression

gate3_klaus_compile:
	$(call vl_build,huc_6280_klaus_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc_6280_klaus_tb.sv)

gate4:
	$(call vl_build,huc_6280_gate4_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc_6280_gate4_tb.sv)
	$(call vl_bin,huc_6280_gate4_tb)

gate5:
	$(call vl_build,huc_6280_gate5_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc_6280_gate5_tb.sv)
	$(call vl_bin,huc_6280_gate5_tb)

gate6:
	$(call vl_build,huc_6280_gate6_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc_6280_gate6_tb.sv)
	$(call vl_bin,huc_6280_gate6_tb)

gate7_mmu:
	$(call vl_build,huc_6280_mmu_tb,\
		hdl/huc_6280_mmu.sv \
		hvl/huc_6280_mmu_tb.sv)
	$(call vl_bin,huc_6280_mmu_tb)

gate7_integration:
	$(call vl_build,huc_6280_gate7_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv \
		hvl/huc_6280_gate7_tb.sv)
	$(call vl_bin,huc_6280_gate7_tb)

gate7: gate7_mmu gate7_integration

gate8:
	$(call vl_build,huc_6280_gate8_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc_6280_gate8_tb.sv)
	$(call vl_bin,huc_6280_gate8_tb)

gate9_functional:
	$(call vl_build,huc_6280_functional_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc_6280_functional_tb.sv)
	$(call vl_bin,huc_6280_functional_tb)

gate9: gate3_regression gate9_functional

gate10_lint:
	$(VERILATOR) --lint-only --Wall --Wno-DECLFILENAME --Wno-UNOPTFLAT \
		--Wno-UNUSEDSIGNAL --top-module $(TOP_NAME) \
		$(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES)

# Yosys 0.30 doesn't read all of the SystemVerilog (integer'() in huc_6280_psg.sv), so it
# gets sv2v's output.
gate10_synth:
	@test -n "$(GATE10_SV2V)" || { echo "[gate10] ERROR: sv2v not found. Set GATE10_SV2V." 1>&2; exit 1; }
	$(GATE10_SV2V) $(VERILOG_HDL_FILES) > $(TOP_NAME)_sv2v.v
	$(GATE10_YOSYS) -q \
		-p "read_verilog $(TOP_NAME)_sv2v.v" \
		-p "hierarchy -check -top $(TOP_NAME)" \
		-p "synth -top $(TOP_NAME) -flatten" \
		-p "dfflibmap -liberty $(GATE10_LIBERTY)" \
		-p "abc -liberty $(GATE10_LIBERTY)" \
		-p "tee -o $(TOP_NAME)_gate10_area.log stat -liberty $(GATE10_LIBERTY)" \
		-p "write_verilog -noattr -simple-lhs $(TOP_NAME)_sta_netlist.v"

gate10_sta: gate10_synth
	@set -o pipefail; \
		GATE10_LIBERTY=$(GATE10_LIBERTY) $(GATE10_OPENSTA) -exit inc/huc_6280_sta.tcl \
		| tee $(TOP_NAME)_gate10_sta.log
	@! grep -q '^Error:' $(TOP_NAME)_gate10_sta.log
	@! grep -Eq 'worst slack[[:space:]]+-' $(TOP_NAME)_gate10_sta.log

gate10: gate10_lint gate10_sta

gate11_timer:
	$(call vl_build,huc_6280_timer_tb,\
		hdl/huc_6280_timer.sv \
		hvl/huc_6280_timer_tb.sv)
	$(call vl_bin,huc_6280_timer_tb)

gate11_peripherals:
	$(call vl_build,huc_6280_peripherals_tb,\
		hdl/huc_6280_gpio.sv \
		hdl/huc_6280_psg.sv \
		hvl/huc_6280_peripherals_tb.sv)
	$(call vl_bin,huc_6280_peripherals_tb)

gate11_integration:
	$(call vl_build,huc_6280_gate11_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv \
		hdl/huc_6280_timer.sv \
		hdl/huc_6280_psg.sv \
		hdl/huc_6280_gpio.sv \
		hvl/huc_6280_gate11_tb.sv)
	$(call vl_bin,huc_6280_gate11_tb)

gate11: gate11_timer gate11_peripherals gate11_integration

gate12:
	$(call vl_build,huc_6280_gate12_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv \
		hdl/huc_6280_timer.sv \
		hdl/huc_6280_psg.sv \
		hdl/huc_6280_gpio.sv \
		hdl/huc6280.sv \
		hvl/huc_6280_gate12_tb.sv)
	$(call vl_bin,huc_6280_gate12_tb)

gate13:
	$(call vl_build,huc_6280_zp_tb,\
		hdl/huc_6280_regs.sv \
		hdl/huc_6280_inst.sv \
		hdl/huc_6280_core.sv \
		hvl/huc_6280_zp_tb.sv)
	$(call vl_bin,huc_6280_zp_tb)

gates: gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9 gate10 gate11 gate12 gate13

clean:
	-rm -rf obj_dir_* qs_work_* qs_*.log
	-rm -f $(TOP_NAME)_sv2v.v $(TOP_NAME)_sta_netlist.v $(TOP_NAME)_gate10_area.log $(TOP_NAME)_gate10_sta.log
	-rm -f $(TOP_NAME)_gate10_sta.tcl .history_sta

.PHONY: help clean gates gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9 gate10 gate11 gate12 \
	gate3_check gate3_smoke gate3_regression_compile gate3_regression \
	gate3_klaus_compile gate7_mmu gate7_integration gate9_functional \
	gate10_lint gate10_synth gate10_sta gate11_timer gate11_peripherals \
	gate11_integration