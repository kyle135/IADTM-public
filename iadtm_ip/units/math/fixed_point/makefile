#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
#               licensed under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  FixedPoint top-level Makefile.  Provides simulation targets
#               (Questa, Xilinx) and Yosys generic synthesis with per-module
#               cell/area reports.
#------------------------------------------------------------------------------

#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL     := /bin/bash
WHOAMI    := $(shell whoami)
HOST_TYPE := $(shell arch)

#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)

IP_NAME   := Math
UNIT_NAME := FixedPoint
TOP_NAME  := FixedPoint

#------------------------------------------------------------------------------
# Include necessary files
#------------------------------------------------------------------------------
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

#------------------------------------------------------------------------------
# HDL/HVL ingredients
#------------------------------------------------------------------------------
C_FILES           := $(FIXEDPOINT_HVL_DIRECTORY)/CModel/FixedPoint.c
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

# Simulation tops consumed by generic tools.mk recipes (which append _tb)
# Keep names here as design roots without _tb suffix.
TOPS := $(sort \
	$(ADD_TOPS) \
	$(COMPARE_TOPS) \
	$(COUNTLEADING_TOPS) \
	$(DIVIDE_TOPS) \
	$(MULTIPLY_TOPS) \
	$(patsubst %_tb,%,$(SHIFTROTATE_TOPS)) \
)

#==============================================================================
# Yosys Generic Synthesis
#==============================================================================
YOSYS := yosys

# Output directories
SYN_DIR        := syn
SYN_REPORT_DIR := $(SYN_DIR)/reports

# All FixedPoint wrapper modules
FIXEDPOINT_MODULES := \
    FixedPointAddSubtract \
    FixedPointCompare \
    FixedPointCountLeadingOnes \
    FixedPointCountLeadingZeros \
    FixedPointDivide \
    FixedPointMultiply \
    FixedPointShiftRotate

# Build include flags for Yosys (-Ipath for each include directory)
YOSYS_INCLUDE_FLAGS := $(addprefix -I,$(VERILOG_INCLUDE))

# Create output directories on demand
$(SYN_DIR) $(SYN_REPORT_DIR):
	@mkdir -p $@

#------------------------------------------------------------------------------
# Pattern rule: synthesize one wrapper module
#   Input  : all HDL source files (sub-modules + wrappers)
#   Output : syn/<Module>.json          — JSON netlist
#            syn/reports/<Module>.log   — full Yosys log
#            syn/reports/<Module>.rpt   — cell / area statistics
#------------------------------------------------------------------------------
$(SYN_DIR)/%.json: $(VERILOG_HDL_FILES) | $(SYN_DIR) $(SYN_REPORT_DIR)
	@echo "================================================================"
	@echo "[YOSYS] Synthesizing $* ..."
	@echo "================================================================"
	$(YOSYS) -l $(SYN_REPORT_DIR)/$*.log -p " \
		read_verilog -sv $(YOSYS_INCLUDE_FLAGS) $(VERILOG_HDL_FILES); \
		hierarchy -check -top $*; \
		proc; opt; \
		fsm; opt; \
		memory; opt; \
		techmap; opt; \
		abc -g AND,OR,XOR,MUX; opt_clean; \
		tee -o $(SYN_REPORT_DIR)/$*.rpt stat -top $*; \
		write_json $@"
	@echo "[YOSYS] $* → $@"
	@echo "[YOSYS] Report → $(SYN_REPORT_DIR)/$*.rpt"
	@echo ""

#------------------------------------------------------------------------------
# yosys_all — synthesize every wrapper and print a combined summary
#------------------------------------------------------------------------------
yosys_all: $(addprefix $(SYN_DIR)/,$(addsuffix .json,$(FIXEDPOINT_MODULES)))
	@echo ""
	@echo "================================================================"
	@echo "  Yosys Synthesis Summary — FixedPoint"
	@echo "================================================================"
	@for mod in $(FIXEDPOINT_MODULES); do \
		echo ""; \
		echo "--- $${mod} ---"; \
		cat $(SYN_REPORT_DIR)/$${mod}.rpt 2>/dev/null || echo "  (no report)"; \
	done
	@echo ""
	@echo "================================================================"
	@echo "  All reports are in $(SYN_REPORT_DIR)/"
	@echo "================================================================"

#------------------------------------------------------------------------------
# Per-module convenience targets:  make yosys_<ModuleName>
#------------------------------------------------------------------------------
yosys_FixedPointAddSubtract:       $(SYN_DIR)/FixedPointAddSubtract.json
yosys_FixedPointCompare:           $(SYN_DIR)/FixedPointCompare.json
yosys_FixedPointCountLeadingOnes:  $(SYN_DIR)/FixedPointCountLeadingOnes.json
yosys_FixedPointCountLeadingZeros: $(SYN_DIR)/FixedPointCountLeadingZeros.json
yosys_FixedPointDivide:            $(SYN_DIR)/FixedPointDivide.json
yosys_FixedPointMultiply:          $(SYN_DIR)/FixedPointMultiply.json
yosys_FixedPointShiftRotate:       $(SYN_DIR)/FixedPointShiftRotate.json

#------------------------------------------------------------------------------
# Clean
#------------------------------------------------------------------------------
clean:
	$(MAKE) -f Add/Makefile clean
	$(MAKE) -f Compare/Makefile clean
	$(MAKE) -f CountLeading/Makefile clean
	$(MAKE) -f Multiply/Makefile clean
	$(MAKE) -f ShiftRotate/Makefile clean

yosys_clean:
	@rm -rf $(SYN_DIR)

clean_all: clean yosys_clean

#------------------------------------------------------------------------------
# Simulation targets
#------------------------------------------------------------------------------
questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

.PHONY: clean yosys_clean clean_all yosys_all questa_all xilinx_all \
        yosys_FixedPointAddSubtract yosys_FixedPointCompare \
        yosys_FixedPointCountLeadingOnes yosys_FixedPointCountLeadingZeros \
        yosys_FixedPointDivide yosys_FixedPointMultiply yosys_FixedPointShiftRotate
