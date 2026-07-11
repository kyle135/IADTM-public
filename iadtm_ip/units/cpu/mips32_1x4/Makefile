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
ORFS_FRONTEND := slang
ORFS_SLANG_OPTS := -D SYNTHESIS

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)

TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))
TB_NAME := mips32_1x4_tb

#----------------------------------------------------------------------------------------
# Clean target
#----------------------------------------------------------------------------------------
clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd *.vvp *.vcd.fst *.jou *.log *.pb *.wdb
	-rm -rf xsim.dir *.timestamp obj_dir obj_dir_*

#----------------------------------------------------------------------------------------
# Simulation targets (using VCS or Verilator)
#----------------------------------------------------------------------------------------
# To run: make sim (uses default SIM tool from tools.mk)
sim: $(TOP_NAME)_tb
	./$(TOP_NAME)_tb

$(TOP_NAME)_tb: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)
	@echo "Building $(TOP_NAME)_tb..."
	$(VCS) $(VCS_FLAGS) $(VERILOG_INCLUDE) $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) -top $(TB_NAME) -o $(TOP_NAME)_tb

#----------------------------------------------------------------------------------------
# Synthesis targets (using OpenROAD/Yosys)
#----------------------------------------------------------------------------------------
orfs_synth:
	@echo "Synthesizing $(TOP_NAME) with OpenROAD..."
	@mkdir -p syn
	cd syn && bash run_synth.sh

orfs_layout:
	@echo "Place and routing $(TOP_NAME)..."
	@cd syn && bash run_pr.sh

#----------------------------------------------------------------------------------------
# Linting
#----------------------------------------------------------------------------------------
verilator_lint:
	verilator --lint-only $(VERILOG_INCLUDE) $(VERILOG_HDL_FILES)

#----------------------------------------------------------------------------------------
# Help target
#----------------------------------------------------------------------------------------
help:
	@echo "mips32_1x4 Makefile targets:"
	@echo "  clean           - Remove generated files"
	@echo "  sim             - Run simulation (VCS/Verilator)"
	@echo "  orfs_synth      - Synthesize with OpenROAD/Yosys"
	@echo "  orfs_layout     - Place & route with OpenROAD"
	@echo "  verilator_lint  - Run Verilator linting"
	@echo "  help            - Show this help message"

.PHONY: clean sim orfs_synth orfs_layout verilator_lint help
