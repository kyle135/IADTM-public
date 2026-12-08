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
# This category has no bench of its own: verilator_all runs each unit's below it
# (VER-059). A unit without a bench fails its own verilator_all.
SUB_UNIT_DIRS         := $(sort $(patsubst %/Makefile,%,$(wildcard $(THIS_MAKEFILE_DIRECTORY)*/Makefile)))
VERILATOR_ALL_TARGETS := $(addprefix verilator_all_,$(notdir $(SUB_UNIT_DIRS)))
verilator_all: $(VERILATOR_ALL_TARGETS)
$(VERILATOR_ALL_TARGETS): verilator_all_%:
	$(MAKE) -C $(THIS_MAKEFILE_DIRECTORY)$* verilator_all
.PHONY: $(VERILATOR_ALL_TARGETS)
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

# Synthesize
.PHONY: clean verilator_all xilinx_all synthesize_design
