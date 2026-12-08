#------------------------------------------------------------------------------
# aoR3000 build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME      := cpu
UNIT_NAME    := aor3000
TOP_NAME     := aoR3000
FPGA_SYNTH_TOP := $(TOP_NAME)
LIBRELANE_CLOCK_PORT := clk
# The third-party aoR3000 sources use signals before declaring them
LIBRELANE_SLANG_OPTS := --allow-use-before-declare

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/aor3000_filelist.mk)

TOPS := $(sort $(AOR3000_TOPS))
# verilator_all runs the Avalon smoke bench, which has no <top>_tb name (VER-059).
VERILATOR_ALL_TARGETS := verilator_avalon_smoke
verilator_all: $(VERILATOR_ALL_TARGETS)
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
AVALON_SMOKE_TB_NAME := aor3000_avalon_smoke_tb
AVALON_SMOKE_TB_FILE := $(AOR3000_DIRECTORY)/hvl/$(AVALON_SMOKE_TB_NAME).sv

.PHONY: help clean verilator_lint verilator_avalon_smoke

help:
	@echo "Targets:"
	@echo "  verilator_lint - Lint imported aoR3000 RTL"
	@echo "  verilator_avalon_smoke - Run reset-vector Avalon fetch smoke test"
	@echo "  clean          - Remove generated build artifacts"

verilator_lint:
	$(VERILATOR) --lint-only --top-module $(TOP_NAME) -Wno-fatal $(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES)

verilator_avalon_smoke:
	$(VERILATOR) --binary --sv --timing --top-module $(AVALON_SMOKE_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD $(addprefix -I,$(VERILOG_INCLUDE)) --Mdir obj_dir_$(AVALON_SMOKE_TB_NAME) -o V$(AVALON_SMOKE_TB_NAME) $(VERILOG_HDL_FILES) $(AVALON_SMOKE_TB_FILE)
	./obj_dir_$(AVALON_SMOKE_TB_NAME)/V$(AVALON_SMOKE_TB_NAME)

clean:
	-rm -f .*.timestamp *.log *.vvp
	-rm -rf obj_dir obj_dir_*