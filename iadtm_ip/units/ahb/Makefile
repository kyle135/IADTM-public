# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../..)

# tools.mk supplies VERILATOR and the UVM_SRC flags; its first rule cleans, so
# keep help as the default goal.
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/ahb/inc/ahb_filelist.mk
.DEFAULT_GOAL := help

VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

# The lint top stays out of the filelist so the child units never elaborate it.
LINT_TOP          := ahb_lint_top
LINT_FILES        := $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) $(AHB_HVL_DIRECTORY)/$(LINT_TOP).sv

help:
	@echo "AHB shared package targets:"
	@echo "  sources         list the shared HDL and HVL sources"
	@echo "  check-sources   verify every listed source exists"
	@echo "  verilator_lint  elaborate the packages and interface against UVM"
	@echo "  clean           remove the lint log"

sources:
	@printf '%s\n' $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)

check-sources:
	@for source in $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES); do \
		test -f "$$source" || { echo "Missing source: $$source" >&2; exit 1; }; \
	done
	@echo "AHB shared sources are present."

# Warnings are fatal. TIMESCALEMOD is off because no package in the repository
# carries a `timescale and ahb_interface does.
verilator_lint: check-sources
	@test -n "$(VERILATOR_UVM_PKG)" || { echo "No uvm_pkg.sv under UVM_SRC=$(UVM_SRC)" >&2; exit 1; }
	set -o pipefail; \
	$(VERILATOR) --lint-only --Wall -Wno-TIMESCALEMOD -sv $(VERILATOR_TIMING) \
		$(addprefix -I,$(VERILOG_INCLUDE)) $(VERILATOR_UVM_INC) $(VERILATOR_DEFINES) \
		--top-module $(LINT_TOP) $(VERILATOR_UVM_PKG) $(LINT_FILES) \
		2>&1 | tee $(LINT_TOP)_verilator_lint.log

clean:
	-rm -f $(LINT_TOP)_verilator_lint.log

.PHONY: help sources check-sources verilator_lint clean
