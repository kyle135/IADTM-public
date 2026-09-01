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
LIBRELANE_CLOCK_PORT := clk

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/aor3000_filelist.mk)

TOPS := $(sort $(AOR3000_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))

.PHONY: help clean verilator_lint

help:
	@echo "Targets:"
	@echo "  verilator_lint - Lint imported aoR3000 RTL"
	@echo "  clean          - Remove generated build artifacts"

verilator_lint:
	$(VERILATOR) --lint-only --top-module $(TOP_NAME) -Wno-fatal $(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES)

clean:
	-rm -f .*.timestamp *.log *.vvp
	-rm -rf obj_dir obj_dir_*