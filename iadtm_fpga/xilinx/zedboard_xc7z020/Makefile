#----------------------------------------------------------------------------------------
# Avnet/Digilent ZedBoard (Zynq-7000 XC7Z020-1CLG484C): PL board shell, Vivado
# non-project flow. Same layout as ../cmod_a7_xc7a35t (tcl/ scripts, one XDC) with
# the image at the board root, as in ../ml505_xc5vlx50t. Vivado runs inside build/,
# so its .Xil/, logs and journals stay out of the source tree.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
BOARD_ROOT :=$(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BUILD_DIR  := $(BOARD_ROOT)/build

include ../../inc/tools.mk

# tools.mk (and the iadtm_ip tools.mk it includes) define rules of their own,
# including "all: quartus_all"; build the bitstream by default instead.
.DEFAULT_GOAL := bit

VIVADO_BIN := $(XILINX_VIVADO_HOME)/bin/vivado
VIVADO     := $(VIVADO_BIN) -mode batch -nojournal -notrace
PART       := xc7z020clg484-1
TOP        := fpga_top
XDC        := $(BOARD_ROOT)/zedboard.xdc
HW_SERVER  ?= localhost:3121

IP_SOURCES := \
	$(IP_ROOT)/units/basic_synchronous_logic/debounce/hdl/debounce.sv \
	$(IP_ROOT)/units/display/vga/hdl/vga_syn_counters.sv

SOURCES     := $(IP_SOURCES) $(wildcard $(BOARD_ROOT)/hdl/*.sv)
SOURCES_TCL := $(BUILD_DIR)/sources.tcl
SYNTH_DCP   := $(BUILD_DIR)/post_synth.dcp
BIT         := $(BUILD_DIR)/zedboard.bit

# Verilator bench (hvl/fpga_top_tb.sv): the clock/reset module falls back to its
# behavioural MMCM model because XILINX_VIVADO is not defined here.
TB_TOP      := fpga_top_tb
TB_SOURCES  := $(SOURCES) $(BOARD_ROOT)/hvl/$(TB_TOP).sv
TB_OBJ_DIR  := $(BUILD_DIR)/obj_$(TB_TOP)
TB_LOG      := $(BUILD_DIR)/$(TB_TOP)_verilator_sim.log

.PHONY: tool-check display verilog synth bit timing program \
	verilator_lint verilator_smoke clean

tool-check:
	@test -x $(VIVADO_BIN) || { echo "Missing Xilinx Vivado: $(VIVADO_BIN)" >&2; exit 1; }

display: tool-check
	@echo "VIVADO_BIN: $(VIVADO_BIN)"
	@echo "PART:       $(PART)"
	@echo "TOP:        $(TOP)"
	@echo "XDC:        $(XDC)"

$(SOURCES_TCL): $(SOURCES) Makefile
	mkdir -p $(BUILD_DIR)
	printf 'set SOURCES {\n' > $@
	for f in $(SOURCES); do printf '  %s\n' "$$f" >> $@; done
	printf '}\n' >> $@

verilog: $(SOURCES_TCL) | tool-check
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_lint.log -source $(BOARD_ROOT)/tcl/lint.tcl \
		-tclargs $(SOURCES_TCL) $(TOP) $(PART)

synth: $(SYNTH_DCP)

$(SYNTH_DCP): $(SOURCES_TCL) $(XDC) $(BOARD_ROOT)/tcl/synth.tcl | tool-check
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_synth.log -source $(BOARD_ROOT)/tcl/synth.tcl \
		-tclargs $(SOURCES_TCL) $(XDC) $(PART) $(TOP)

bit: $(BIT)

$(BIT): $(SYNTH_DCP) $(BOARD_ROOT)/tcl/impl.tcl
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_impl.log -source $(BOARD_ROOT)/tcl/impl.tcl \
		-tclargs $(SYNTH_DCP) $(BIT)

# Print the timing summary of the last routed design.
timing: $(BIT)
	@grep -A 12 "Design Timing Summary" $(BUILD_DIR)/post_route_timing.rpt

program: $(BIT)
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_program.log -source $(BOARD_ROOT)/tcl/program.tcl \
		-tclargs $(BIT) $(HW_SERVER)

verilator_lint:
	mkdir -p $(BUILD_DIR)
	$(VERILATOR) --lint-only -Wall -Wno-fatal --timing -sv \
		--top-module $(TB_TOP) $(TB_SOURCES) 2>&1 | tee $(BUILD_DIR)/$(TB_TOP)_verilator_lint.log

verilator_smoke:
	mkdir -p $(BUILD_DIR)
	$(VERILATOR) --binary --timing -sv -Wno-fatal -j 4 \
		--top-module $(TB_TOP) --Mdir $(TB_OBJ_DIR) $(TB_SOURCES)
	set -o pipefail; $(TB_OBJ_DIR)/V$(TB_TOP) | tee $(TB_LOG)
	@grep -q '^PASS' $(TB_LOG)

clean:
	rm -rf $(BUILD_DIR)
