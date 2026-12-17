# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
# Define System Variables
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY        := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../..)
IADTM_VIP_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
# Design variables
IP_NAME                 := cache
UNIT_NAME               := cache
TOP_NAME                := cache
LIBRELANE_TOP                := direct_mapped_cache_controller
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/inc/$(IP_NAME)_filelist.mk)
-include $(abspath $(IADTM_VIP_DIRECTORY)/units/$(IP_NAME)/inc/$(IP_NAME)_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
TOPS                    := $(TOP_NAME)
VERILOG_INCLUDE         := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES       := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(sort $(ALL_VERILOG_HVL_FILES))

#----------------------------------------------------------------------------------------
# Test Parameters
#----------------------------------------------------------------------------------------

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
# Clean
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir

# Simulate
# This category has no bench of its own (VER-059). verilator_all runs the regression
# entries of the units below it through tools/run_regression.py, which knows each
# unit's bench target from tools/regression_targets.txt (a UVM bench runs questa_all,
# ddr_arb runs verilator_smoke) and compares the results with the baseline.
VERILATOR_ALL_TARGETS := regression_units
verilator_all: $(VERILATOR_ALL_TARGETS)
regression_units:
	python3 $(IADTM_IP_DIRECTORY)/tools/run_regression.py --only '^iadtm_ip/units/cache/'
.PHONY: regression_units
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
# questa_all runs questa_all in each unit below this category that has a Makefile,
# then fails naming those that failed (VER-061): the category has no bench of its own.
QUESTA_ALL_TARGETS := questa_units
questa_units:
	@failed=; \
	for mk in */Makefile; do \
		[ -f "$$mk" ] || continue; \
		d=$$(dirname $$mk); \
		$(MAKE) --no-print-directory -C $$d questa_all || failed="$$failed $$d"; \
	done; \
	if [ -n "$$failed" ]; then echo "[questa] failed:$$failed" 1>&2; exit 1; fi
.PHONY: questa_units

# Synthesize
.PHONY: clean verilator_all xilinx_all synthesize_design
