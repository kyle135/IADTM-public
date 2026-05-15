#----------------------------------------------------------------------------------------
# Ingredients
#----------------------------------------------------------------------------------------
# Define System Variables
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
#----------------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#----------------------------------------------------------------------------------------
# Design variables
IP_NAME    := axim
UNIT_NAME  := axim_bram
TOP_NAME   := axim_bram
#----------------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
#----------------------------------------------------------------------------------------
# Test Parameters
#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
# Clean
clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp

# Simulate
iverilog_all: .iverilog.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

#----------------------------------------------------------------------------------------
# Register-map / memory-map generation (PeakRDL)
#----------------------------------------------------------------------------------------
# Source of truth: rdl/axim_bram.rdl
# Requires: pip install peakrdl peakrdl-c peakrdl-html peakrdl-ipxact
#
# Note: regblock is intentionally omitted - the unit exposes a memory window,
# not a register file, so peakrdl-regblock has nothing to generate.
RDL_SRC      := $(THIS_MAKEFILE_DIRECTORY)rdl/axim_bram.rdl
RDL_GEN_DIR  := $(THIS_MAKEFILE_DIRECTORY)rdl/gen
IPXACT_OUT   := $(THIS_MAKEFILE_DIRECTORY)ipxact/memoryMap.xml

rdl-header: $(RDL_SRC)
	@mkdir -p $(RDL_GEN_DIR)
	peakrdl c-header $(RDL_SRC) -o $(RDL_GEN_DIR)/bram_regs.h

rdl-html: $(RDL_SRC)
	@mkdir -p $(RDL_GEN_DIR)/docs
	peakrdl html $(RDL_SRC) -o $(RDL_GEN_DIR)/docs

rdl-ipxact: $(RDL_SRC)
	@mkdir -p $(dir $(IPXACT_OUT))
	peakrdl ipxact $(RDL_SRC) -o $(IPXACT_OUT)

rdl-all: rdl-header rdl-html rdl-ipxact

rdl-clean:
	-rm -rf $(RDL_GEN_DIR)
	-rm -f  $(IPXACT_OUT)

#----------------------------------------------------------------------------------------
# Yosys synthesis (generic)
#----------------------------------------------------------------------------------------
SYN_DIR        := $(THIS_MAKEFILE_DIRECTORY)syn
SYN_SRC_SV_TOP := $(THIS_MAKEFILE_DIRECTORY)hdl/axim_bram.sv
SYN_SRC_SV_MEM := $(abspath $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv)
SYN_SRC_V      := $(SYN_DIR)/axim_bram.v
SYN_SCRIPT     := $(SYN_DIR)/synth.ys

$(SYN_SRC_V): $(SYN_SRC_SV_TOP) $(SYN_SRC_SV_MEM)
	@mkdir -p $(SYN_DIR)
	sv2v $(SYN_SRC_SV_MEM) $(SYN_SRC_SV_TOP) -w $(SYN_SRC_V)

yosys-synth: $(SYN_SRC_V)
	yosys -l $(SYN_DIR)/synth.log -p "script $(SYN_SCRIPT)"

yosys-clean:
	-rm -f $(SYN_SRC_V) $(SYN_DIR)/synth.log

.PHONY: clean iverilog_all xilinx_all questa_all \
        rdl-header rdl-html rdl-ipxact rdl-all rdl-clean \
        yosys-synth yosys-clean
