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

.PHONY: help clean regression sw_regression iverilog_syntax_hdl iverilog_null_compile iverilog_all iverilog_ea_all iverilog_bus_cycle_all iverilog_bus_grant_all iverilog_stack_all iverilog_gate7_all iverilog_exception_all iverilog_interrupt_all iverilog_operand_all iverilog_bus_all iverilog_muldiv_all iverilog_bcd_all iverilog_fetch_all iverilog_arbiter_all iverilog_condition_all iverilog_branch_all iverilog_control_length_all iverilog_gate7_unit_all iverilog_fetch_controller_all iverilog_instruction_prefix_all verilator_compile_for_simulation verilator_all xilinx_all questa_all \
	gate11 gate11_lint gate11_sv2v gate11_sim_sv2v gate11_osu018 gate11_sim_osu018 gate11_ml505 \
	gate12 gate12_sw gate13

help:
	@echo "Targets:"
	@echo "  iverilog_syntax_hdl               - HDL-only syntax check (shared tools.mk recipe)"
	@echo "  iverilog_null_compile             - Alias for HDL-only syntax check"
	@echo "  iverilog_compile_for_simulation   - Compile mot_68000_tb with Icarus (shared tools.mk recipe)"
	@echo "  iverilog_all                      - Compile + run mot_68000_tb (shared tools.mk recipe)"
	@echo "  iverilog_ea_all                   - Compile + run mot_68000_ea_tb with Icarus"
	@echo "  iverilog_bus_cycle_all            - Compile + run the Gate 9 bus-state trace test"
	@echo "  iverilog_bus_grant_all            - Compile + run the /BR-/BG-/BGACK arbitration test"
	@echo "  iverilog_stack_all                - Compile + run the Gate 7 stack-sequencer test"
	@echo "  iverilog_gate7_all                - Compile + run integrated Gate 7 call/return test"
	@echo "  iverilog_exception_all            - Compile + run integrated Gate 8 exception-entry test"
	@echo "  iverilog_interrupt_all            - Compile + run integrated Gate 8 interrupt/trace test"
	@echo "  iverilog_operand_all              - Compile + run SR-immediate and CHK operand-form test"
	@echo "  iverilog_bus_all                  - Compile + run the Gate 9 system bus test"
	@echo "  iverilog_muldiv_all               - Compile + run the MUL/DIV unit test (random vs. reference)"
	@echo "  iverilog_bcd_all                  - Compile + run the exhaustive BCD unit test"
	@echo "  iverilog_fetch_all                - Compile + run bus-backed fetch test"
	@echo "  iverilog_arbiter_all              - Compile + run shared bus-arbiter test"
	@echo "  iverilog_condition_all            - Compile + run condition-code test"
	@echo "  iverilog_branch_all               - Compile + run branch-target test"
	@echo "  iverilog_control_length_all      - Compile + run Gate 7 length test"
	@echo "  iverilog_gate7_unit_all          - Run the focused Gate 7 unit regressions"
	@echo "  iverilog_fetch_controller_all    - Compile + run fetch-controller integration"
	@echo "  iverilog_instruction_prefix_all  - Compile + run prefix commit test"
	@echo "  iverilog_system_all              - Gate 12: assemble + run the system bring-up monitor"
	@echo "  iverilog_timing_all               - Gate 13: assemble + run the cycle-accurate-timing probe"
	@echo "  sw_regression                     - Assemble and run the sw/ test programs (directed + functional)"
	@echo "  regression                        - The full suite: every Icarus bench, the EA bench, sw/, and Verilator"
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
	@echo "  gate12                            - Gate 12: system bring-up (ROM/RAM/I-O map) with the smoke and primes programs"
	@echo "  gate13                            - Gate 13: instruction cycle counts vs the datasheet table (sw/timing_regression.py)"
	@echo "  clean                             - Remove generated build artifacts"

iverilog_syntax_hdl: .iverilog.lint.timestamp
iverilog_null_compile: iverilog_syntax_hdl
iverilog_all: .iverilog.simulate.timestamp
iverilog_ea_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_ea_tb -o mot_68000_ea_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_ea_tb.sv
	$(VVP) -n mot_68000_ea_tb.vvp
iverilog_bus_cycle_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bus_cycle_tb -o mot_68000_bus_cycle_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_cycle_tb.sv
	$(VVP) -n mot_68000_bus_cycle_tb.vvp
iverilog_bus_grant_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bus_grant_tb -o mot_68000_bus_grant_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_grant_tb.sv
	$(VVP) -n mot_68000_bus_grant_tb.vvp
iverilog_stack_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_stack_tb -o mot_68000_stack_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_stack_tb.sv
	$(VVP) -n mot_68000_stack_tb.vvp
iverilog_gate7_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_gate7_tb -o mot_68000_gate7_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_gate7_tb.sv
	$(VVP) -n mot_68000_gate7_tb.vvp
iverilog_exception_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_exception_tb -o mot_68000_exception_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_exception_tb.sv
	$(VVP) -n mot_68000_exception_tb.vvp
iverilog_interrupt_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_interrupt_tb -o mot_68000_interrupt_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_interrupt_tb.sv
	$(VVP) -n mot_68000_interrupt_tb.vvp
iverilog_operand_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_operand_tb -o mot_68000_operand_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_operand_tb.sv
	$(VVP) -n mot_68000_operand_tb.vvp
iverilog_bus_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bus_tb -o mot_68000_bus_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_tb.sv
	$(VVP) -n mot_68000_bus_tb.vvp
iverilog_muldiv_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_muldiv_tb -o mot_68000_muldiv_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_muldiv_tb.sv
	$(VVP) -n mot_68000_muldiv_tb.vvp
iverilog_bcd_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bcd_tb -o mot_68000_bcd_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bcd_tb.sv
	$(VVP) -n mot_68000_bcd_tb.vvp
iverilog_fetch_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_fetch_tb -o mot_68000_fetch_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_fetch_tb.sv
	$(VVP) -n mot_68000_fetch_tb.vvp
iverilog_arbiter_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bus_arbiter_tb -o mot_68000_bus_arbiter_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_arbiter_tb.sv
	$(VVP) -n mot_68000_bus_arbiter_tb.vvp
iverilog_condition_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_condition_tb -o mot_68000_condition_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_condition_tb.sv
	$(VVP) -n mot_68000_condition_tb.vvp
iverilog_branch_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_branch_tb -o mot_68000_branch_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_branch_tb.sv
	$(VVP) -n mot_68000_branch_tb.vvp
iverilog_control_length_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_control_length_tb -o mot_68000_control_length_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_control_length_tb.sv
	$(VVP) -n mot_68000_control_length_tb.vvp
iverilog_gate7_unit_all: iverilog_all iverilog_condition_all iverilog_branch_all iverilog_control_length_all iverilog_bus_cycle_all iverilog_bus_grant_all iverilog_arbiter_all iverilog_stack_all iverilog_fetch_all iverilog_gate7_all iverilog_exception_all iverilog_interrupt_all iverilog_operand_all iverilog_bus_all iverilog_muldiv_all iverilog_bcd_all iverilog_fetch_controller_all iverilog_instruction_prefix_all
iverilog_fetch_controller_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_fetch_controller_tb -o mot_68000_fetch_controller_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_fetch_controller_tb.sv
	$(VVP) -n mot_68000_fetch_controller_tb.vvp
iverilog_instruction_prefix_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_instruction_prefix_tb -o mot_68000_instruction_prefix_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_instruction_prefix_tb.sv
	$(VVP) -n mot_68000_instruction_prefix_tb.vvp
#------------------------------------------------------------------------------
# Gate 12: system bring-up. A real (not directed-test-harness) program, assembled with
# vasm and run on hvl/mot_68000_system_tb.sv's ROM/RAM/UART memory map. Not part of
# `regression`: it is a bring-up demonstration, not a correctness check of new RTL.
#------------------------------------------------------------------------------
GATE12_OUT  := sw/system/out
GATE12_VASM ?= $(firstword $(wildcard sw/bin/vasmm68k_mot) sw/tools/vasm/vasmm68k_mot)
iverilog_system_all:
	@mkdir -p $(GATE12_OUT)
	$(GATE12_VASM) -Fbin -m68000 -no-opt -o $(GATE12_OUT)/monitor.bin sw/system/monitor.s
	python3 sw/mkhex.py $(GATE12_OUT)/monitor.bin $(GATE12_OUT)/monitor.hex
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_system_tb -o mot_68000_system_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_system_tb.sv
	$(VVP) -n mot_68000_system_tb.vvp +HEX=$(GATE12_OUT)/monitor.hex

# Gate 13: cycle-accurate-timing probe (first slice). Measures real retire-to-retire bus
# cycles for a fixed, known register-direct/immediate instruction sequence and compares
# against doc/mc68000_timing_tables.md. A diagnosis tool, not a correctness gate (see that
# doc and hvl/mot_68000_timing_tb.sv for scope/caveats); not part of `regression`.
GATE13_OUT  := sw/system/out
GATE13_VASM ?= $(firstword $(wildcard sw/bin/vasmm68k_mot) sw/tools/vasm/vasmm68k_mot)
iverilog_timing_all:
	@mkdir -p $(GATE13_OUT)
	$(GATE13_VASM) -Fbin -m68000 -no-opt -o $(GATE13_OUT)/timing.bin sw/system/timing.s
	python3 sw/mkhex.py $(GATE13_OUT)/timing.bin $(GATE13_OUT)/timing.hex
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_timing_tb -o mot_68000_timing_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_timing_tb.sv
	$(VVP) -n mot_68000_timing_tb.vvp +HEX=$(GATE13_OUT)/timing.hex

# Gate 10: the regression floor. One target, every check; it gates every later change.
sw_regression:
	$(MAKE) -C $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/sw regression
regression: iverilog_gate7_unit_all iverilog_ea_all sw_regression gate12 gate13 verilator_all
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
GATE11_ISE_HOME   ?= /NAS/tools/xilinx/14.7/ISE_DS/ISE
GATE11_ISE        := env -u LD_LIBRARY_PATH XILINX=$(GATE11_ISE_HOME)
GATE11_ISE_BIN    := $(GATE11_ISE_HOME)/bin/lin64
GATE11_ML505      := $(GATE11_OUT)/ml505
GATE11_ML505_PART := xc5vlx50t-1-ff1136

gate11: gate11_lint gate11_sim_sv2v gate11_osu018 gate11_sim_osu018 gate11_ml505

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

#------------------------------------------------------------------------------
# Gate 12: system bring-up. The core in a 68000-style memory map (ROM, RAM, I/O, a /BERR
# watchdog, autovectored interrupts) running the sw/system programs; see the README.
#------------------------------------------------------------------------------
gate12_sw:
	$(MAKE) -C $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/sw system

gate12: gate12_sw
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_system_tb -o mot_68000_system_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_system_tb.sv
	$(VVP) -n mot_68000_system_tb.vvp +ROM=sw/out/sys_smoke.hex +NAME=smoke +EXPECT=sw/system/sys_smoke.expect
	$(VVP) -n mot_68000_system_tb.vvp +ROM=sw/out/sys_primes.hex +NAME=primes +EXPECT=sw/system/sys_primes.expect

#------------------------------------------------------------------------------
# Gate 13: cycle-accurate timing. sw/timing_regression.py runs every case of the
# datasheet table (sw/cycle_table.py) on the program bench and compares the measured
# instruction time with it; sw/timing_known.txt lists the documented exceptions.
#------------------------------------------------------------------------------
gate13:
	cd sw && python3 timing_regression.py --summary

clean:
	-rm -f .*.timestamp
	-rm -rf $(GATE11_OUT)
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vvp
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
