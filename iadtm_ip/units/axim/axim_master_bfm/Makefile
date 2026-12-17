# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)

IP_NAME           := axim
UNIT_NAME         := axim_master_bfm
TOP_NAME          := axim_master_bfm
VERILATOR_USE_UVM := 0

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(IADTM_IP_DIRECTORY)/units/axim/axim_master_bfm/inc/axim_master_bfm_filelist.mk

# The reusable source list (what consumers include) excludes the self-test bench.
BFM_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
ALL_VERILOG_HVL_FILES += $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/axim_master_bfm_tb.sv)

TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

help:
	@echo "AXI master BFM targets:"
	@echo "  sources        list the BFM source"
	@echo "  check-sources  verify every listed source exists"
	@echo "  verilator_all  build and run the BFM self-test (hvl/axim_master_bfm_tb.sv)"

sources:
	@printf '%s\n' $(BFM_HVL_FILES)

check-sources:
	@for source in $(BFM_HVL_FILES); do \
		test -f "$$source" || { echo "Missing source: $$source" >&2; exit 1; }; \
	done
	@echo "AXI master BFM sources are present."

verilator_all: .verilator.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -rf obj_dir_*
	-rm -f *.log
	-rm -f *.vcd

.PHONY: help sources check-sources verilator_all clean
