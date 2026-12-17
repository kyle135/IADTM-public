# Author: Kyle D. Gilsdorf
SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := cpu
UNIT_NAME := sony_spc700
TOPS :=
ALTERA_SYNTH_DEVICE := EP4CGX150DF31I7

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/inc/sony_spc700_filelist.mk)

VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))

# The bench runs from cycles_check; verilator_all runs `check` (VER-059).
VERILATOR_ALL_TARGETS := check
verilator_all: $(VERILATOR_ALL_TARGETS)

clean: clean_global

lint:
	$(VERILATOR) --lint-only -Wall --top-module sony_spc700 $(VERILOG_HDL_FILES)

# Every opcode's cycle count and length against the reference table.
cycles_check:
	$(VERILATOR) --binary --sv --timing --top-module sony_spc700_cycles_tb -O3 \
	    -Wno-fatal -Wno-TIMESCALEMOD --Mdir /tmp/sony_spc700_cycles_tb -o sim \
	    $(VERILOG_HDL_FILES) $(SONY_SPC700_HVL_DIRECTORY)/sony_spc700_cycles_tb.sv
	/tmp/sony_spc700_cycles_tb/sim

check: lint cycles_check

# One spctest program alone on the core (not stored here; the full ROM runs through
# make rom_check in consoles/snes): make prog_check SPC_PROG=<path> [SPC_LAST=<hex>]
prog_check:
	@test -n "$(SPC_PROG)" || { echo "usage: make prog_check SPC_PROG=<path> [SPC_LAST=<hex>]"; exit 2; }
	$(VERILATOR) --binary --sv --timing --top-module sony_spc700_prog_tb -O3 \
	    -Wno-fatal -Wno-TIMESCALEMOD --Mdir /tmp/sony_spc700_prog_tb -o sim \
	    $(VERILOG_HDL_FILES) $(SONY_SPC700_HVL_DIRECTORY)/sony_spc700_prog_tb.sv
	/tmp/sony_spc700_prog_tb/sim +PROG=$(abspath $(SPC_PROG)) +LAST=$(if $(SPC_LAST),$(SPC_LAST),FFFF)

.PHONY: clean lint cycles_check check prog_check
