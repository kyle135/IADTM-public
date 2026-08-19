SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../..)

include $(IADTM_IP_DIRECTORY)/units/ahb/inc/ahb_filelist.mk

VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

help:
	@echo "AHB shared package targets:"
	@echo "  sources        list the shared HDL and HVL sources"
	@echo "  check-sources  verify every listed source exists"

sources:
	@printf '%s\n' $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)

check-sources:
	@for source in $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES); do \
		test -f "$$source" || { echo "Missing source: $$source" >&2; exit 1; }; \
	done
	@echo "AHB shared sources are present."

.PHONY: help sources check-sources
