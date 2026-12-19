# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Hitachi SH-2 (SH7604). The benches, their programs and the fit flow are the Sega
# Saturn's, in consoles/ss; the targets here run them there (see NO_HVL.md).
#------------------------------------------------------------------------------
SHELL := /bin/bash

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := cpu
UNIT_NAME := hit_sh2
TOP_NAME  := hit_sh2

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

.DEFAULT_GOAL := help

# No <top>_tb bench here
TOPS              :=
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
SS                := $(IADTM_IP_DIRECTORY)/units/consoles/ss

.PHONY: help sh2_lint trace trace_ce timing fit

help:
	@echo "hit_sh2 targets:"
	@echo "  sh2_lint  Verilator -Wall on hit_sh2 alone; errors fail, warnings are counted"
	@echo "  trace     the trace suite against the reference interpreter (consoles/ss sh2_trace)"
	@echo "  trace_ce  the same with idle clocks between i_ce pulses (sh2_trace_ce)"
	@echo "  timing    cycle counts against the pipeline model (sh2_timing)"
	@echo "  fit       Vivado out of context on the XC7Z020 (sh2_fit)"

sh2_lint:
	$(VERILATOR) --lint-only --sv -Wall -Wno-fatal --top-module $(TOP_NAME) \
	    $(VERILOG_HDL_FILES) > $(TOP_NAME)_lint.log 2>&1 || { cat $(TOP_NAME)_lint.log; exit 1; }
	@echo "sh2_lint: no errors, $$(grep -c '%Warning' $(TOP_NAME)_lint.log) warnings ($(TOP_NAME)_lint.log)"

trace trace_ce timing fit:
	$(MAKE) -C $(SS) sh2_$@
