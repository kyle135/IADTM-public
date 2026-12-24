# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# QMTECH XC7K325T development board (Kintex-7 XC7K325T-1FFG676C), Vivado without a project,
# as in ../zedboard_xc7z020. Two images, chosen with IMAGE:
#   shell  hdl/fpga_top.sv: LEDs and buttons, no vendor IP. The first thing to load.
#   ddr3   hdl/ddr3_test_top.sv: Vivado's DDR3 controller and a test of all 256 MB.
# Vivado runs inside build/$(IMAGE)/, so its .Xil/, logs and journals stay out of the tree.
#
#   make bit     [IMAGE=ddr3]   # build/<image>/qmtech_xc7k325t_<image>.bit
#   make program [IMAGE=ddr3]   # load it over a JTAG cable on J1
#   make read    IMAGE=ddr3     # print the memory test's results over the same cable
#   make sim_check              # every bench, no Vivado needed
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
BOARD_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip

# The free Vivado licence covers the XC7K325T from 2026.1 (README, "Vivado"). Its installer's
# tree may differ from the one tools.mk looks for; then give XILINX_VIVADO_HOME to make.
XILINX_VIVADO_VERSIONS ?= 2026.1

include ../../inc/tools.mk

# tools.mk (and the iadtm_ip tools.mk it includes) define rules of their own,
# including "all: quartus_all"; build the bitstream by default instead.
.DEFAULT_GOAL := bit

VIVADO_BIN := $(XILINX_VIVADO_HOME)/bin/vivado
VIVADO     := $(VIVADO_BIN) -mode batch -nojournal -notrace
PART       := xc7k325tffg676-1
HW_SERVER  ?= localhost:3121

IMAGE      ?= shell
TOP_shell  := fpga_top
TOP_ddr3   := ddr3_test_top
TOP        := $(TOP_$(IMAGE))
ifeq ($(TOP),)
$(error IMAGE=$(IMAGE): use shell or ddr3)
endif
BUILD_DIR  := $(BOARD_ROOT)/build/$(IMAGE)
SIM_DIR    := $(BOARD_ROOT)/build/sim

SHARED_SOURCES := \
	$(IP_ROOT)/units/basic_synchronous_logic/debounce/hdl/debounce.sv \
	$(BOARD_ROOT)/hdl/qk7_clk_rst.sv
SOURCES_shell := $(SHARED_SOURCES) $(BOARD_ROOT)/hdl/fpga_top.sv
SOURCES_ddr3  := $(SHARED_SOURCES) \
	$(BOARD_ROOT)/hdl/qk7_jtag_status.sv \
	$(BOARD_ROOT)/hdl/ddr3_mem_test.sv \
	$(BOARD_ROOT)/hdl/ddr3_test_top.sv
SOURCES       := $(SOURCES_$(IMAGE))
XDCS_shell    := $(BOARD_ROOT)/qmtech_xc7k325t.xdc
XDCS_ddr3     := $(XDCS_shell) $(BOARD_ROOT)/ddr3_test.xdc
XDCS          := $(XDCS_$(IMAGE))
MIG_PRJ_shell := -
MIG_PRJ_ddr3  := $(BOARD_ROOT)/mig/ddr3_mig.prj
MIG_PRJ       := $(MIG_PRJ_$(IMAGE))

SOURCES_TCL := $(BUILD_DIR)/sources.tcl
SYNTH_DCP   := $(BUILD_DIR)/post_synth.dcp
BIT         := $(BUILD_DIR)/qmtech_xc7k325t_$(IMAGE).bit

.PHONY: tool-check display verilog synth bit timing program read \
	pin_check verilator_lint verilator_smoke ddr3_check sim_check clean

tool-check:
	@test -x $(VIVADO_BIN) || { echo "Missing Xilinx Vivado: $(VIVADO_BIN) (set XILINX_VIVADO_HOME)" >&2; exit 1; }

display: tool-check
	@echo "VIVADO_BIN: $(VIVADO_BIN)"
	@echo "PART:       $(PART)"
	@echo "IMAGE:      $(IMAGE)"
	@echo "TOP:        $(TOP)"
	@echo "XDCS:       $(XDCS)"

#----------------------------------------------------------------------------------------
# Vivado
#----------------------------------------------------------------------------------------
$(SOURCES_TCL): $(SOURCES) $(XDCS) Makefile
	mkdir -p $(BUILD_DIR)
	{ echo 'set SOURCES {'; printf '  %s\n' $(SOURCES); echo '}'; \
	  echo 'set XDCS {'; printf '  %s\n' $(XDCS); echo '}'; } > $@

verilog: $(SOURCES_TCL) | tool-check
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_lint.log -source $(BOARD_ROOT)/tcl/lint.tcl \
		-tclargs $(SOURCES_TCL) $(PART) $(TOP) $(MIG_PRJ)

synth: $(SYNTH_DCP)

$(SYNTH_DCP): $(SOURCES_TCL) $(filter-out -,$(MIG_PRJ)) $(BOARD_ROOT)/tcl/synth.tcl \
		$(BOARD_ROOT)/tcl/ddr3_mig.tcl | tool-check
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_synth.log -source $(BOARD_ROOT)/tcl/synth.tcl \
		-tclargs $(SOURCES_TCL) $(PART) $(TOP) $(MIG_PRJ)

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

read: | tool-check
	@test "$(IMAGE)" = ddr3 || { echo "make read is for IMAGE=ddr3" >&2; exit 1; }
	mkdir -p $(BUILD_DIR)
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_read.log -source $(BOARD_ROOT)/tcl/ddr3_read.tcl \
		-tclargs $(HW_SERVER)

#----------------------------------------------------------------------------------------
# Checks without Vivado. The clock module falls back to its behavioural model, and
# hvl/ddr3_mig_model.sv stands for the generated controller, because XILINX_VIVADO is not
# defined here.
#----------------------------------------------------------------------------------------
VLT_FLAGS     := --timing -sv -Wno-fatal -Wno-TIMESCALEMOD
SHELL_SIM     := $(SOURCES_shell) $(BOARD_ROOT)/hvl/fpga_top_tb.sv
DDR3_SIM      := $(SOURCES_ddr3) $(BOARD_ROOT)/hvl/bscane2_model.sv \
	$(BOARD_ROOT)/hvl/ddr3_mig_model.sv $(BOARD_ROOT)/hvl/ddr3_test_tb.sv
DDR3_FAULTS   := 0 1 2 3 4 5 6 7

# Every pin in the XDCs and the controller's .prj against qmtech_xc7k325t_master.xdc
pin_check:
	python3 $(BOARD_ROOT)/sw/pin_check.py $(BOARD_ROOT)

verilator_lint:
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --lint-only -Wall $(VLT_FLAGS) --top-module fpga_top_tb $(SHELL_SIM) \
		2>&1 | tee $(SIM_DIR)/fpga_top_tb_verilator_lint.log
	$(VERILATOR) --lint-only -Wall $(VLT_FLAGS) --top-module ddr3_test_tb $(DDR3_SIM) \
		2>&1 | tee $(SIM_DIR)/ddr3_test_tb_verilator_lint.log

verilator_smoke:
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --binary $(VLT_FLAGS) -j 2 --top-module fpga_top_tb \
		--Mdir $(SIM_DIR)/obj_fpga_top_tb $(SHELL_SIM) > $(SIM_DIR)/fpga_top_tb_build.log 2>&1 \
		|| { grep -m10 %Error $(SIM_DIR)/fpga_top_tb_build.log; exit 1; }
	set -o pipefail; $(SIM_DIR)/obj_fpga_top_tb/Vfpga_top_tb | tee $(SIM_DIR)/fpga_top_tb.log
	@grep -q '^PASS' $(SIM_DIR)/fpga_top_tb.log

# The memory test on good memory and on seven planted faults (hvl/ddr3_mig_model.sv)
ddr3_check:
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --binary $(VLT_FLAGS) -j 2 --top-module ddr3_test_tb \
		--Mdir $(SIM_DIR)/obj_ddr3_test_tb $(DDR3_SIM) > $(SIM_DIR)/ddr3_test_tb_build.log 2>&1 \
		|| { grep -m10 %Error $(SIM_DIR)/ddr3_test_tb_build.log; exit 1; }
	@bad=0; for f in $(DDR3_FAULTS); do \
		$(SIM_DIR)/obj_ddr3_test_tb/Vddr3_test_tb +FAULT=$$f > $(SIM_DIR)/ddr3_test_tb_$$f.log 2>&1; \
		grep -E '^(PASS|FAIL|\[FAIL\])' $(SIM_DIR)/ddr3_test_tb_$$f.log; \
		grep -q '^PASS' $(SIM_DIR)/ddr3_test_tb_$$f.log || bad=1; \
	done; exit $$bad

sim_check: pin_check verilator_smoke ddr3_check

clean:
	rm -rf $(BOARD_ROOT)/build
