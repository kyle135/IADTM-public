SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := cpu
UNIT_NAME := ricoh_5a22
FPGA_SYNTH_TOP := rico_5a22
# The regression bench is plusarg-driven (make regression), so it is not a TOPS entry.
TOPS := ricoh_5a22_register_file ricoh_5a22_decoder ricoh_5a22_alu

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/inc/ricoh_5a22_filelist.mk)

VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

clean: clean_global

regression:
	python3 $(THIS_MAKEFILE_DIRECTORY)sw/run_regression.py

cycle_smoke:
	$(VERILATOR) --binary --sv --timing --top-module ricoh_5a22_cycle_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir /tmp/ricoh_5a22_cycle_tb -o sim $(VERILOG_HDL_FILES) \
	    $(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_cycle_tb.sv
	/tmp/ricoh_5a22_cycle_tb/sim

cycle_modes:
	$(VERILATOR) --binary --sv --timing --top-module ricoh_5a22_cycle_modes_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir /tmp/ricoh_5a22_cycle_modes_tb -o sim $(VERILOG_HDL_FILES) \
	    $(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_cycle_modes_tb.sv
	/tmp/ricoh_5a22_cycle_modes_tb/sim

muldiv_check:
	$(VERILATOR) --binary --sv --timing --top-module ricoh_5a22_muldiv_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir /tmp/ricoh_5a22_muldiv_tb -o sim $(VERILOG_HDL_FILES) \
	    $(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_muldiv_tb.sv
	/tmp/ricoh_5a22_muldiv_tb/sim

irq_check:
	$(VERILATOR) --binary --sv --timing --top-module ricoh_5a22_irq_tb \
	    -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(addprefix -I,$(VERILOG_INCLUDE)) \
	    --Mdir /tmp/ricoh_5a22_irq_tb -o sim $(VERILOG_HDL_FILES) \
	    $(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_irq_tb.sv
	/tmp/ricoh_5a22_irq_tb/sim

# Yosys generic synthesis: fails on errors or inferred latches; prints the cell count.
synth_check:
	yosys -p "read_verilog -sv -Iinc $(sort $(wildcard hdl/*.sv)); synth -top rico_5a22 -flatten; check -assert; stat" \
	    > /tmp/ricoh_5a22_yosys.log 2>&1 || (tail -20 /tmp/ricoh_5a22_yosys.log; exit 1)
	@if grep -q '\$$_DLATCH' /tmp/ricoh_5a22_yosys.log; then echo "synth_check: latch inferred"; exit 1; fi
	@grep -E "cells$$|_DFF" /tmp/ricoh_5a22_yosys.log | tail -5
	@echo "synth_check: PASS"

# Gate 8 regression floor: unit benches, directed regression, cycle/interrupt benches, synthesis.
check:
	bash sw/run_all.sh
	$(MAKE) lint cycle_smoke cycle_modes irq_check muldiv_check synth_check

# Zero-warning Verilator lint (-Wall) of the core and the SNES blocks.
lint:
	$(VERILATOR) --lint-only -Wall -Iinc --top-module rico_5a22 $(sort $(wildcard hdl/*.sv))
	$(VERILATOR) --lint-only -Wall -Iinc --top-module ricoh_5a22_muldiv hdl/ricoh_5a22_muldiv.sv

# Optional third-party Klaus Dormann 6502 functional test (ROM not stored in the repo):
#   make klaus KLAUS_ROM=/path/to/6502_functional_test.bin
klaus:
	python3 sw/run_klaus.py --rom-bin $(KLAUS_ROM)

.PHONY: clean regression cycle_smoke cycle_modes irq_check synth_check check klaus lint muldiv_check
