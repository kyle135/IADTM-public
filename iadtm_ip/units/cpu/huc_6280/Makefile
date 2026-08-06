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
GATE10_OPENSTA ?= $(shell which sta 2>/dev/null)

TOPS              := $(sort $(HUC_6280_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

MOS_HDL  := ../mos_6502/hdl

help:
	@echo "Targets: gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9 gate10 gate11 gate12"
	@echo "         gate3_check gate3_smoke gate3_regression gate3_klaus_compile gates"

gate1:
	iverilog -g2012 -s huc_6280_regs_tb -o /tmp/huc_6280_regs_tb.vvp \
		hdl/huc_6280_regs.sv hvl/huc_6280_regs_tb.sv
	vvp /tmp/huc_6280_regs_tb.vvp

gate2:
	iverilog -g2012 -s huc_6280_decode_tb -o /tmp/huc_6280_decode_tb.vvp \
		$(MOS_HDL)/mos_6502_decoder.sv hdl/huc_6280_decoder.sv \
		hvl/huc_6280_decode_tb.sv
	vvp /tmp/huc_6280_decode_tb.vvp

gate3_check:
	iverilog -g2012 -s huc6280 -o /tmp/huc6280_gate3.vvp \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv hdl/huc_6280_timer.sv hdl/huc_6280_psg.sv \
		hdl/huc_6280_gpio.sv hdl/huc6280.sv

gate3_smoke:
	iverilog -g2012 -s huc6280_baseline_tb -o /tmp/huc6280_baseline_tb.vvp \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc6280_baseline_tb.sv
	vvp /tmp/huc6280_baseline_tb.vvp

gate3_regression_compile:
	iverilog -g2012 -s huc_6280_regression_tb -o /tmp/huc6280_regression_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_regression_tb.sv

gate3_regression: gate3_regression_compile
	python3 ../mos_6502/sw/run_regression.py --no-compile \
		--sim-bin /tmp/huc6280_regression_tb.out \
		--reset-vector 0xFFFE \
		--brk-vector 0xFFF6 \
		--exclude jmp_ind_page_wrap

gate3: gate3_check gate3_smoke gate3_regression

gate3_klaus_compile:
	iverilog -g2012 -s huc_6280_klaus_tb -o /tmp/huc6280_klaus_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_klaus_tb.sv

gate4:
	iverilog -g2012 -s huc_6280_gate4_tb -o /tmp/huc6280_gate4_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_gate4_tb.sv
	vvp /tmp/huc6280_gate4_tb.out

gate5:
	iverilog -g2012 -s huc_6280_gate5_tb -o /tmp/huc6280_gate5_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_gate5_tb.sv
	vvp /tmp/huc6280_gate5_tb.out

gate6:
	iverilog -g2012 -s huc_6280_gate6_tb -o /tmp/huc6280_gate6_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_gate6_tb.sv
	vvp /tmp/huc6280_gate6_tb.out

gate7_mmu:
	iverilog -g2012 -s huc_6280_mmu_tb -o /tmp/huc6280_mmu_tb.out \
		hdl/huc_6280_mmu.sv hvl/huc_6280_mmu_tb.sv
	vvp /tmp/huc6280_mmu_tb.out

gate7_integration:
	iverilog -g2012 -s huc_6280_gate7_tb -o /tmp/huc6280_gate7_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv hvl/huc_6280_gate7_tb.sv
	vvp /tmp/huc6280_gate7_tb.out

gate7: gate7_mmu gate7_integration

gate8:
	iverilog -g2012 -s huc_6280_gate8_tb -o /tmp/huc6280_gate8_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_gate8_tb.sv
	vvp /tmp/huc6280_gate8_tb.out

gate9_functional:
	iverilog -g2012 -s huc_6280_functional_tb -o /tmp/huc6280_functional_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_functional_tb.sv
	vvp /tmp/huc6280_functional_tb.out

gate9: gate3_regression gate9_functional

gate10_lint:
	$(VERILATOR) --lint-only --Wall --Wno-DECLFILENAME --Wno-UNOPTFLAT \
		--Wno-UNUSEDSIGNAL --top-module $(TOP_NAME) \
		$(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES)

gate10_synth:
	$(GATE10_YOSYS) -q \
		-p "read_verilog -sv $(VERILOG_HDL_FILES)" \
		-p "hierarchy -check -top $(TOP_NAME)" \
		-p "synth -top $(TOP_NAME) -flatten" \
		-p "dfflibmap -liberty $(GATE10_LIBERTY)" \
		-p "abc -liberty $(GATE10_LIBERTY)" \
		-p "write_verilog -noattr -simple-lhs $(TOP_NAME)_sta_netlist.v"

gate10_sta: gate10_synth
	@set -o pipefail; \
		GATE10_LIBERTY=$(GATE10_LIBERTY) $(GATE10_OPENSTA) -exit inc/huc_6280_sta.tcl \
		| tee $(TOP_NAME)_gate10_sta.log
	@! grep -q '^Error:' $(TOP_NAME)_gate10_sta.log
	@! grep -Eq 'worst slack[[:space:]]+-' $(TOP_NAME)_gate10_sta.log

gate10: gate10_lint gate10_sta

gate11_timer:
	iverilog -g2012 -s huc_6280_timer_tb -o /tmp/huc6280_timer_tb.out \
		hdl/huc_6280_timer.sv hvl/huc_6280_timer_tb.sv
	vvp /tmp/huc6280_timer_tb.out

gate11_peripherals:
	iverilog -g2012 -s huc_6280_peripherals_tb -o /tmp/huc6280_peripherals_tb.out \
		hdl/huc_6280_gpio.sv hdl/huc_6280_psg.sv \
		hvl/huc_6280_peripherals_tb.sv
	vvp /tmp/huc6280_peripherals_tb.out

gate11_integration:
	iverilog -g2012 -s huc_6280_gate11_tb -o /tmp/huc6280_gate11_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv hdl/huc_6280_timer.sv hdl/huc_6280_psg.sv \
		hdl/huc_6280_gpio.sv hvl/huc_6280_gate11_tb.sv
	vvp /tmp/huc6280_gate11_tb.out

gate11: gate11_timer gate11_peripherals gate11_integration

gate12:
	iverilog -g2012 -s huc_6280_gate12_tb -o /tmp/huc6280_gate12_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv hdl/huc_6280_timer.sv hdl/huc_6280_psg.sv \
		hdl/huc_6280_gpio.sv hdl/huc6280.sv hvl/huc_6280_gate12_tb.sv
	vvp /tmp/huc6280_gate12_tb.out

gates: gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9 gate10 gate11 gate12

clean:
	-rm -f *.vvp
	-rm -f $(TOP_NAME)_sta_netlist.v $(TOP_NAME)_gate10_sta.log
	-rm -f $(TOP_NAME)_gate10_sta.tcl .history_sta

.PHONY: help clean gates gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9 gate10 gate11 gate12 \
	gate3_check gate3_smoke gate3_regression_compile gate3_regression \
	gate3_klaus_compile gate7_mmu gate7_integration gate9_functional \
	gate10_lint gate10_synth gate10_sta gate11_timer gate11_peripherals \
	gate11_integration