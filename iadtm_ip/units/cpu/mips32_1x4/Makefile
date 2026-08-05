SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := cpu
UNIT_NAME  := mips32_1x4
TOP_NAME   := mips32_1x4

# mips32_1x4 is the quad-core wrapper; it instantiates 4× mips32_1 cores plus
# ahb_4_to_1_arbiter + icache_4kb per core. Reuse slang frontend for consistency
# with mips32_1.
LIBRELANE_SLANG_OPTS := -D SYNTHESIS

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)

TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(THIS_MAKEFILE_DIRECTORY)/hvl/mips32_1x4_tb.sv
C_FILES :=
TB_NAME := mips32_1x4_tb

#----------------------------------------------------------------------------------------
# Clean target
#----------------------------------------------------------------------------------------
clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd *.vvp *.vcd.fst *.jou *.log *.pb *.wdb
	-rm -rf xsim.dir *.timestamp obj_dir obj_dir_*

verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
verilator_lint: .verilator.lint.timestamp
sim: verilator_all

#----------------------------------------------------------------------------------------
# Help target
#----------------------------------------------------------------------------------------
help:
	@echo "mips32_1x4 Makefile targets:"
	@echo "  clean           - Remove generated files"
	@echo "  sim             - Run simulation (VCS/Verilator)"
	@echo "  librelane_synth - Synthesize with LibreLane"
	@echo "  librelane       - Run the full LibreLane ASIC flow"
	@echo "  verilator_lint  - Run Verilator linting"
	@echo "  help            - Show this help message"

.PHONY: clean sim verilator_compile_for_simulation verilator_all verilator_lint help
