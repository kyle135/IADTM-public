# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../..)
IP_NAME    := wishbone
UNIT_NAME  := wishbone
TOP_NAME   := wish_bone_interface
VERILATOR_USE_UVM := 0

# tools.mk supplies the Verilator rules; its first rule cleans, so keep help as the
# default goal.
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/wishbone/inc/wishbone_filelist.mk
.DEFAULT_GOAL := help

# The checker's self-test bench stays out of the filelist so the child units never
# elaborate it.
TOPS              := $(TOP_NAME)
SHARED_HVL_FILES  := $(sort $(ALL_VERILOG_HVL_FILES))
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES :=
VERILOG_HVL_FILES := $(SHARED_HVL_FILES) $(WISHBONE_HVL_DIRECTORY)/$(TOP_NAME)_tb.sv

help:
	@echo "Wishbone shared-interface targets:"
	@echo "  sources        list the shared verification sources"
	@echo "  check-sources  verify every listed source exists"
	@echo "  verilator_all  run the protocol checker's self-test bench"
	@echo "  clean          remove the self-test build and logs"

sources:
	@printf '%s\n' $(SHARED_HVL_FILES)

check-sources:
	@for source in $(VERILOG_HVL_FILES); do \
		test -f "$$source" || { echo "Missing source: $$source" >&2; exit 1; }; \
	done
	@echo "Wishbone shared sources are present."

clean:
	-rm -rf obj_dir_*
	-rm -f *.vcd
	-rm -f *.log
	-rm -f *.timestamp

verilator_all: .verilator.simulate.timestamp

.PHONY: help sources check-sources clean verilator_all
