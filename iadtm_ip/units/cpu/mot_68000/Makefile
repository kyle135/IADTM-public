# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# MOT_68000 build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME      := cpu
UNIT_NAME    := mot_68000
TOP_NAME     := mot_68000
LIBRELANE_CLOCK_PORT := i_clk

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/mot_68000_filelist.mk)

TOPS := $(sort $(MOT_68000_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

# ccache has returned stale objects for these benches: runs that end at time 0 with exit
# status 0 and no PASS line. Always compile them.
export CCACHE_DISABLE := 1

# Each directed bench is built with Verilator into obj_dir_<bench>/ (git ignores
# obj_dir_*) and run directly with the same plusargs as before.
# $(call vl_build,<top module>,<bench source>)   $(call vl_run,<top module>) <plusargs>
vl_build = $(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_BUILD_JOBS) \
	$(addprefix -I,$(VERILOG_INCLUDE)) --top-module $(1) --Mdir obj_dir_$(1) -o V$(1) \
	$(VERILOG_HDL_FILES) $(2)
vl_run   = ./obj_dir_$(1)/V$(1)

.PHONY: help clean regression sw_regression verilator_lint verilator_all verilator_ea_all verilator_bus_cycle_all verilator_bus_grant_all verilator_stack_all verilator_gate7_all verilator_exception_all verilator_interrupt_all verilator_operand_all verilator_bus_all verilator_muldiv_all verilator_bcd_all verilator_fetch_all verilator_arbiter_all verilator_condition_all verilator_branch_all verilator_control_length_all verilator_gate7_unit_all verilator_fetch_controller_all verilator_instruction_prefix_all verilator_compile_for_simulation  xilinx_all questa_all \
	gate11 gate11_lint gate11_sv2v gate11_sim_sv2v gate11_osu018 gate11_sim_osu018 gate11_ml505 gate11_sim_ml505 gate11_sdf_ml505 \
	gate12 gate12_sw gate13 timing_probe ce_check step_check

help:
	@echo "Targets:"
	@echo "  verilator_lint                    - Verilator lint of the design and mot_68000_tb (shared tools.mk recipe)"
	@echo "  verilator_ea_all                  - Compile + run mot_68000_ea_tb with Verilator"
	@echo "  verilator_bus_cycle_all           - Compile + run the Gate 9 bus-state trace test"
	@echo "  verilator_bus_grant_all           - Compile + run the /BR-/BG-/BGACK arbitration test"
	@echo "  verilator_stack_all               - Compile + run the Gate 7 stack-sequencer test"
	@echo "  verilator_gate7_all               - Compile + run integrated Gate 7 call/return test"
	@echo "  verilator_exception_all           - Compile + run integrated Gate 8 exception-entry test"
	@echo "  verilator_interrupt_all           - Compile + run integrated Gate 8 interrupt/trace test"
	@echo "  verilator_operand_all             - Compile + run SR-immediate and CHK operand-form test"
	@echo "  verilator_bus_all                 - Compile + run the Gate 9 system bus test"
	@echo "  verilator_muldiv_all              - Compile + run the MUL/DIV unit test (random vs. reference)"
	@echo "  verilator_bcd_all                 - Compile + run the exhaustive BCD unit test"
	@echo "  verilator_fetch_all               - Compile + run bus-backed fetch test"
	@echo "  verilator_arbiter_all             - Compile + run shared bus-arbiter test"
	@echo "  verilator_condition_all           - Compile + run condition-code test"
	@echo "  verilator_branch_all              - Compile + run branch-target test"
	@echo "  verilator_control_length_all      - Compile + run Gate 7 length test"
	@echo "  verilator_gate7_unit_all          - Run the focused Gate 7 unit regressions"
	@echo "  verilator_fetch_controller_all    - Compile + run fetch-controller integration"
	@echo "  verilator_instruction_prefix_all  - Compile + run prefix commit test"
	@echo "  timing_probe                      - Diagnostic: per-instruction clocks for 43 register-direct cases; no pass/fail"
	@echo "  step_check STEP_TESTS=<dir>       - Gate 17: SingleStepTests/m68000 vectors (v1/) against sw/step_baseline.txt"
	@echo "  sw_regression                     - Assemble and run the sw/ test programs (directed + functional)"
	@echo "  regression                        - The full suite: the Gate 7 unit benches, the EA bench, sw/, gate12, gate13, ce_check and mot_68000_tb"
	@echo "  ce_check                          - sw/ and gate13 again with i_ce pulsing (CE_PERIOD=7 by default: the Mega Drive's MCLK/7)"
	@echo "  verilator_compile_for_simulation  - Compile mot_68000_tb with Verilator (shared tools.mk recipe)"
	@echo "  verilator_all                     - Compile + run mot_68000_tb with Verilator (shared tools.mk recipe)"
	@echo "  xilinx_all                        - Xilinx xsim target (shared tools.mk recipe)"
	@echo "  questa_all                        - Questa target (shared tools.mk recipe)"
	@echo "  gate11                            - Gate 11: lint, both simulations, OSU018 and ML505"
	@echo "  gate11_lint                       - Verilator -Wall lint of the RTL (zero warnings)"
	@echo "  gate11_sim_sv2v                   - sw/ regression on sv2v's Verilog (what Yosys and XST read)"
	@echo "  gate11_osu018                     - Yosys mapped to OSU018 + OpenSTA at the 30 ns i_clk"
	@echo "  gate11_sim_osu018                 - sw/ regression on the OSU018 gate-level netlist"
	@echo "  gate11_ml505                      - ISE 14.7 implementation + timing on the ML505's XC5VLX50T"
	@echo "  gate11_sim_ml505                  - sw/ regression on the ML505 netlist (needs gate11_ml505)"
	@echo "  gate11_sdf_ml505                  - The same netlist with its routed delays, in Questa (needs gate11_ml505)"
	@echo "  gate12                            - Gate 12: system bring-up (ROM/RAM/I-O map) with the smoke and primes programs"
	@echo "  gate13                            - Gate 13: instruction cycle counts vs the datasheet table (sw/timing_regression.py)"
	@echo "  clean                             - Remove generated build artifacts"

verilator_lint: .verilator.lint.timestamp
verilator_ea_all:
	$(call vl_build,mot_68000_ea_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_ea_tb.sv)
	$(call vl_run,mot_68000_ea_tb)
verilator_bus_cycle_all:
	$(call vl_build,mot_68000_bus_cycle_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_cycle_tb.sv)
	$(call vl_run,mot_68000_bus_cycle_tb)
verilator_bus_grant_all:
	$(call vl_build,mot_68000_bus_grant_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_grant_tb.sv)
	$(call vl_run,mot_68000_bus_grant_tb)
verilator_stack_all:
	$(call vl_build,mot_68000_stack_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_stack_tb.sv)
	$(call vl_run,mot_68000_stack_tb)
verilator_gate7_all:
	$(call vl_build,mot_68000_gate7_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_gate7_tb.sv)
	$(call vl_run,mot_68000_gate7_tb)
verilator_exception_all:
	$(call vl_build,mot_68000_exception_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_exception_tb.sv)
	$(call vl_run,mot_68000_exception_tb)
verilator_interrupt_all:
	$(call vl_build,mot_68000_interrupt_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_interrupt_tb.sv)
	$(call vl_run,mot_68000_interrupt_tb)
verilator_operand_all:
	$(call vl_build,mot_68000_operand_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_operand_tb.sv)
	$(call vl_run,mot_68000_operand_tb)
verilator_bus_all:
	$(call vl_build,mot_68000_bus_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_tb.sv)
	$(call vl_run,mot_68000_bus_tb)
verilator_muldiv_all:
	$(call vl_build,mot_68000_muldiv_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_muldiv_tb.sv)
	$(call vl_run,mot_68000_muldiv_tb)
verilator_bcd_all:
	$(call vl_build,mot_68000_bcd_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_bcd_tb.sv)
	$(call vl_run,mot_68000_bcd_tb)
verilator_fetch_all:
	$(call vl_build,mot_68000_fetch_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_fetch_tb.sv)
	$(call vl_run,mot_68000_fetch_tb)
verilator_arbiter_all:
	$(call vl_build,mot_68000_bus_arbiter_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_arbiter_tb.sv)
	$(call vl_run,mot_68000_bus_arbiter_tb)
verilator_condition_all:
	$(call vl_build,mot_68000_condition_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_condition_tb.sv)
	$(call vl_run,mot_68000_condition_tb)
verilator_branch_all:
	$(call vl_build,mot_68000_branch_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_branch_tb.sv)
	$(call vl_run,mot_68000_branch_tb)
verilator_control_length_all:
	$(call vl_build,mot_68000_control_length_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_control_length_tb.sv)
	$(call vl_run,mot_68000_control_length_tb)
verilator_gate7_unit_all: verilator_all verilator_condition_all verilator_branch_all verilator_control_length_all verilator_bus_cycle_all verilator_bus_grant_all verilator_arbiter_all verilator_stack_all verilator_fetch_all verilator_gate7_all verilator_exception_all verilator_interrupt_all verilator_operand_all verilator_bus_all verilator_muldiv_all verilator_bcd_all verilator_fetch_controller_all verilator_instruction_prefix_all
verilator_fetch_controller_all:
	$(call vl_build,mot_68000_fetch_controller_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_fetch_controller_tb.sv)
	$(call vl_run,mot_68000_fetch_controller_tb)
verilator_instruction_prefix_all:
	$(call vl_build,mot_68000_instruction_prefix_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_instruction_prefix_tb.sv)
	$(call vl_run,mot_68000_instruction_prefix_tb)
# Gate 13: cycle-accurate-timing probe (first slice). Measures real retire-to-retire bus
# cycles for a fixed, known register-direct/immediate instruction sequence and compares
# against doc/mc68000_timing_tables.md. A diagnosis tool, not a correctness gate (see that
# doc and hvl/mot_68000_timing_tb.sv for scope/caveats); not part of `regression`.
GATE13_OUT  := sw/system/out
GATE13_VASM ?= $(firstword $(wildcard sw/bin/vasm) sw/tools/vasm/vasmm68k_mot)
timing_probe:
	@mkdir -p $(GATE13_OUT)
	$(GATE13_VASM) -Fbin -m68000 -no-opt -o $(GATE13_OUT)/timing.bin sw/system/timing.s
	python3 sw/mkhex.py $(GATE13_OUT)/timing.bin $(GATE13_OUT)/timing.hex
	$(call vl_build,mot_68000_timing_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_timing_tb.sv)
	$(call vl_run,mot_68000_timing_tb) +HEX=$(GATE13_OUT)/timing.hex

# Gate 17: golden single-instruction vectors. STEP_TESTS is the v1/ directory of
# https://github.com/SingleStepTests/m68000 (not in this repository). Fails if any file
# passes fewer tests than sw/step_baseline.txt records; STEP_RECORD=1 rewrites it.
STEP_TESTS ?=
step_check:
	@test -d "$(STEP_TESTS)" || { echo "Set STEP_TESTS to the SingleStepTests/m68000 v1/ directory"; exit 1; }
	$(call vl_build,mot_68000_step_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_step_tb.sv)
	python3 sw/run_step_tests.py "$(STEP_TESTS)" obj_dir_mot_68000_step_tb/Vmot_68000_step_tb sw/step_baseline.txt $(if $(STEP_RECORD),--record)

# Gate 10: the regression floor. One target, every check; it gates every later change.
sw_regression:
	$(MAKE) -C $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/sw regression
regression: verilator_gate7_unit_all verilator_ea_all sw_regression gate12 gate13 ce_check verilator_all
	@echo "[mot_68000] regression PASS"
verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

#------------------------------------------------------------------------------
# Gate 11: synthesis closure. Targets a 16.67 MHz CPU clock, i.e. a 30 ns i_clk
# (syn/mot_68000_sta.sdc). Outputs go to syn/out/ (git-ignored).
#------------------------------------------------------------------------------
GATE11_OUT        := syn/out
GATE11_V          := $(GATE11_OUT)/mot_68000_sv2v.v
GATE11_SV2V       ?= $(firstword $(wildcard /NAS/tools/sv2v/bin/sv2v) $(SV2V))
GATE11_LIBERTY    ?= /usr/share/qflow/tech/osu018/osu018_stdcells.lib
GATE11_YOSYS      ?= $(shell which yosys 2>/dev/null)
GATE11_OPENSTA    ?= $(shell which sta 2>/dev/null)
GATE11_ISE_HOME   ?= $(XILINX_ISE_HOME)
# The licence as tools.mk's XILINX_ISE_ENV passes it; without it MAP stops (BUG-081).
GATE11_ISE         = env -u LD_LIBRARY_PATH XILINX=$(GATE11_ISE_HOME) \
                     $(if $(wildcard $(XILINX_ISE_LICENSE)),LM_LICENSE_FILE=$(XILINX_ISE_LICENSE):$$LM_LICENSE_FILE)
GATE11_ISE_BIN    := $(GATE11_ISE_HOME)/bin/lin64
GATE11_ML505      := $(GATE11_OUT)/ml505
GATE11_ML505_PART := xc5vlx50t-1-ff1136

gate11: gate11_lint gate11_sim_sv2v gate11_osu018 gate11_sim_osu018 gate11_ml505 gate11_sim_ml505

gate11_lint:
	$(VERILATOR) --lint-only -Wall --top-module $(TOP_NAME) \
		$(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES)

# Yosys 0.30 and XST don't read the SystemVerilog directly; both take sv2v's output.
gate11_sv2v: $(GATE11_V)
$(GATE11_V): $(VERILOG_HDL_FILES)
	@mkdir -p $(GATE11_OUT)
	$(GATE11_SV2V) --top=$(TOP_NAME) -w $@ $(VERILOG_HDL_FILES)

# The software regression on sv2v's output checks the conversion both synthesis flows
# depend on.
gate11_sim_sv2v: $(GATE11_V)
	cd sw && python3 run_regression.py --design ../$(GATE11_V)

# OSU018: `tribuf` before `synth` keeps t_dat/t_halt_n tri-state (otherwise the
# optimiser treats 'z as don't-care); syn/mot_68000_osu018_map.sv maps them to
# TBUFX1, and syn/mot_68000_osu018.abc adds buffering and sizing. Pre-layout only.
gate11_osu018: $(GATE11_V)
	$(GATE11_YOSYS) -q -l $(GATE11_OUT)/mot_68000_osu018_yosys.log \
		-p "read_verilog $(GATE11_V)" \
		-p "hierarchy -check -top $(TOP_NAME)" \
		-p "proc" -p "flatten" -p "tribuf" \
		-p "synth -top $(TOP_NAME)" \
		-p "techmap -map syn/mot_68000_osu018_map.sv" \
		-p "dfflibmap -liberty $(GATE11_LIBERTY)" \
		-p "abc -liberty $(GATE11_LIBERTY) -script syn/mot_68000_osu018.abc" \
		-p "opt_clean" \
		-p "tee -o $(GATE11_OUT)/mot_68000_osu018_stat.txt stat -liberty $(GATE11_LIBERTY)" \
		-p "write_verilog -noattr -simple-lhs $(GATE11_OUT)/mot_68000_osu018.v"
	@set -o pipefail; \
		GATE11_LIBERTY=$(GATE11_LIBERTY) GATE11_NETLIST=$(GATE11_OUT)/mot_68000_osu018.v \
		$(GATE11_OPENSTA) -exit syn/mot_68000_sta.tcl | tee $(GATE11_OUT)/mot_68000_osu018_sta.log
	@! grep -q '^Error' $(GATE11_OUT)/mot_68000_osu018_sta.log
	@! grep -Eq 'worst slack[[:space:]]+-' $(GATE11_OUT)/mot_68000_osu018_sta.log
	@! grep -Eq 'VIOLATED' $(GATE11_OUT)/mot_68000_osu018_sta.log
	@grep -E 'Number of cells|DFFSR|Chip area' $(GATE11_OUT)/mot_68000_osu018_stat.txt
	@grep -E 'worst slack|^tns' $(GATE11_OUT)/mot_68000_osu018_sta.log

# The software regression on the mapped netlist, with the cells' specify delays and a
# 40 ns i_clk (run_regression.py --gate-level). Needs gate11_osu018 first.
GATE11_CELLS ?= $(dir $(GATE11_LIBERTY))osu018_stdcells.v
gate11_sim_osu018:
	cd sw && python3 run_regression.py --gate-level \
		--design ../$(GATE11_OUT)/mot_68000_osu018.v $(GATE11_CELLS)

# ML505 (XC5VLX50T, ISE 14.7): XST 14.7 rejects sv2v's `function automatic`, as in
# iadtm_fpga/xilinx/ml505_xc5vlx50t, so the keyword is stripped (no function recurses).
gate11_ml505: $(GATE11_V)
	@mkdir -p $(GATE11_ML505)/xst/tmp
	sed 's/function automatic /function /g' $(GATE11_V) > $(GATE11_ML505)/mot_68000.v
	printf 'verilog work "mot_68000.v"\n' > $(GATE11_ML505)/mot_68000.prj
	cd $(GATE11_ML505) && $(GATE11_ISE) $(GATE11_ISE_BIN)/xst -ifn $(CURDIR)/syn/mot_68000_ml505.xst -ofn mot_68000.syr
	cd $(GATE11_ML505) && $(GATE11_ISE) $(GATE11_ISE_BIN)/ngdbuild -p $(GATE11_ML505_PART) \
		-uc $(CURDIR)/syn/mot_68000_ml505.ucf mot_68000.ngc mot_68000.ngd
	cd $(GATE11_ML505) && $(GATE11_ISE) $(GATE11_ISE_BIN)/map -w -p $(GATE11_ML505_PART) \
		-o mot_68000_map.ncd mot_68000.ngd mot_68000.pcf
	cd $(GATE11_ML505) && $(GATE11_ISE) $(GATE11_ISE_BIN)/par -w mot_68000_map.ncd mot_68000.ncd mot_68000.pcf
	cd $(GATE11_ML505) && $(GATE11_ISE) $(GATE11_ISE_BIN)/trce -v 10 -u 10 -o mot_68000.twr mot_68000.ncd mot_68000.pcf
	@grep -A3 '^Slice Logic Utilization' $(GATE11_ML505)/mot_68000_map.mrp || true
	@grep -E 'Timing summary|Timing errors|Score|Minimum period|Maximum frequency' $(GATE11_ML505)/mot_68000.twr
	@grep -q 'Timing errors: 0' $(GATE11_ML505)/mot_68000.twr

# The software regression on the placed and routed ML505 netlist, with our own models of
# its cells and no delays: that XST built what the RTL says. Needs gate11_ml505 first.
# netgen adds an SDF call and a glbl module, which Verilator has no use for.
gate11_sim_ml505:
	cd $(GATE11_ML505) && $(GATE11_ISE) $(GATE11_ISE_BIN)/netgen -sim -ofmt verilog -w \
		-pcf mot_68000.pcf mot_68000.ncd mot_68000_netgen.v > netgen.log
	sed -e '/sdf_annotate/d' -e '/^endmodule/q' $(GATE11_ML505)/mot_68000_netgen.v > $(GATE11_ML505)/mot_68000_netlist.v
	cd sw && python3 run_regression.py --design ../syn/mot_68000_ml505_cells.sv ../$(GATE11_ML505)/mot_68000_netlist.v

# The same netlist with its routed delays and timing checks (SDF), in Questa at the 30 ns
# it was constrained to, with ISE's own models read where ISE keeps them. Once with the
# slowest delays (setup) and once with the fastest (hold). Needs gate11_ml505 first. Not part
# of gate11: it needs Questa.
GATE11_SIMPRIMS ?= $(GATE11_ISE_HOME)/verilog/src/simprims
gate11_sdf_ml505:
	cd $(GATE11_ML505) && $(GATE11_ISE) $(GATE11_ISE_BIN)/netgen -sim -ofmt verilog -w \
		-pcf mot_68000.pcf mot_68000.ncd mot_68000_max.v > netgen_max.log
	cd $(GATE11_ML505) && $(GATE11_ISE) $(GATE11_ISE_BIN)/netgen -sim -ofmt verilog -w -s min \
		-pcf mot_68000.pcf mot_68000.ncd mot_68000_min.v > netgen_min.log
	for c in max min; do \
		sed -e '/sdf_annotate/d' -e '/^endmodule/q' $(GATE11_ML505)/mot_68000_$$c.v > $(GATE11_ML505)/mot_68000_sdf_$$c.v; \
	done
	cd sw && { for c in max min; do \
		python3 run_regression.py --design ../$(GATE11_ML505)/mot_68000_sdf_$$c.v \
			--sdf ../$(GATE11_ML505)/mot_68000_$$c.sdf --models $(GATE11_SIMPRIMS) --corner $$c \
			> out/sdf_$$c.log 2>&1 & eval $$c=$$!; done; \
		r=0; wait $$max || r=1; wait $$min || r=1; cat out/sdf_max.log out/sdf_min.log; exit $$r; }

#------------------------------------------------------------------------------
# Gate 12: system bring-up. The core in a 68000-style memory map (ROM, RAM, I/O, a /BERR
# watchdog, autovectored interrupts) running the sw/system programs; see the README.
#------------------------------------------------------------------------------
gate12_sw:
	$(MAKE) -C $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/sw system

gate12: gate12_sw
	$(call vl_build,mot_68000_system_tb,$(MOT_68000_HVL_DIRECTORY)/mot_68000_system_tb.sv)
	$(call vl_run,mot_68000_system_tb) +ROM=sw/out/sys_smoke.hex +NAME=smoke +EXPECT=sw/system/sys_smoke.expect
	$(call vl_run,mot_68000_system_tb) +ROM=sw/out/sys_primes.hex +NAME=primes +EXPECT=sw/system/sys_primes.expect

#------------------------------------------------------------------------------
# Gate 13: cycle-accurate timing. sw/timing_regression.py runs every case of the
# datasheet table (sw/cycle_table.py) on the program bench and compares the measured
# instruction time with it; sw/timing_known.txt lists the documented exceptions.
#------------------------------------------------------------------------------
gate13:
	cd sw && python3 timing_regression.py --summary

#------------------------------------------------------------------------------
# Clock enable: the sw/ suite and the Gate 13 timing cases with i_ce rising twice
# every CE_PERIOD clocks (2 = always high). The program bench counts bus states only
# on enabled clocks, so every result and every measured time must equal the
# always-enabled run's.
#------------------------------------------------------------------------------
CE_PERIOD ?= 7
ce_check:
	$(MAKE) -C $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/sw ce CE_PERIOD=$(CE_PERIOD)
	cd sw && python3 timing_regression.py --summary --plusarg +CE_PERIOD=$(CE_PERIOD)

clean:
	-rm -f .*.timestamp
	-rm -rf $(GATE11_OUT)
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -rf obj_dir_*
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f *.simv *.simv.daidir ucli.key vc_hdrs.h novas.* verdiLog
	-rm -rf obj_dir obj_dir_*
