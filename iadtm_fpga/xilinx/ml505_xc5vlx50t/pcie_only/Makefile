# Author: Kyle D. Gilsdorf
# The PCIe-only image for the ML505 (HW-031), in its own build/ directory: nothing here
# touches the main design's ../build. Targets: check (the benches), link_check (the real
# core in ISim), bit, program-hs2, clean.
PCIE_ONLY  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
BOARD_ROOT := $(abspath $(PCIE_ONLY)/..)
BUILD_DIR  := $(PCIE_ONLY)/build
include ../../../inc/tools.mk

SV2V    := $(SV2V_HOME)/bin/sv2v
ISE_BIN := $(XILINX_ISE_HOME)/bin/lin64
ISE_ENV := env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME)
PART    := xc5vlx50t-1-ff1136
OPENOCD := /NAS/tools/oss-cad-suite/bin/openocd

PROBE_SOURCES := $(PCIE_ONLY)/hdl/pcie_probe.sv $(PCIE_ONLY)/hdl/pcie_sniffer.sv \
                 $(BOARD_ROOT)/hdl/ml505_jtag_debug.sv
TOP_SOURCES   := $(PCIE_ONLY)/hdl/pcie_only_top.sv $(BOARD_ROOT)/hdl/ml505_pcie.sv \
                 $(BOARD_ROOT)/hdl/ml505_pcie_tlp.sv

# Xilinx's core: the main Makefile's file list, copied and fixed as there, plus the probe.
PCIE_BLK_XILINX := $(XILINX_ISE_HOME)/../EDK/hw/XilinxProcessorIPLib/pcores/block_plus_v1_13_a/hdl/verilog
PCIE_BLK_DIR    := $(BUILD_DIR)/pcie_blk
PCIE_BLK_FILES  := $(shell sed -n '/^PCIE_BLK_FILES := /,/[^\\]$$/p' $(BOARD_ROOT)/Makefile | sed 's/^PCIE_BLK_FILES := //; s/\\$$//')
B := $(BUILD_DIR)/pcie_only

.PHONY: all bit timing program-hs2 check link_check clean
all: bit
bit: $(B).bit

$(BUILD_DIR):
	mkdir -p $@

$(PCIE_BLK_DIR)/.probed: $(BOARD_ROOT)/scripts/pcie_blk_fix.py $(PCIE_ONLY)/scripts/pcie_probe_insert.py | $(BUILD_DIR)
	python3 $(BOARD_ROOT)/scripts/pcie_blk_fix.py $(PCIE_BLK_XILINX) $(PCIE_BLK_DIR)
	python3 $(PCIE_ONLY)/scripts/pcie_probe_insert.py $(PCIE_BLK_DIR)
	touch $@

# As in the main Makefile, XST rejects automatic functions on a nonblocking right-hand side.
$(B).v: $(TOP_SOURCES) $(PROBE_SOURCES) | $(BUILD_DIR)
	$(SV2V) -D SYNTHESIS -D XILINX_ISE -w $@ $(TOP_SOURCES) $(PROBE_SOURCES)
	sed -i 's/function automatic /function /g' $@

$(B).ngc: $(B).v $(PCIE_BLK_DIR)/.probed pcie_only.xst
	test -n "$(PCIE_BLK_FILES)"
	printf 'verilog work "%s"\n' $(addprefix $(PCIE_BLK_DIR)/,$(addsuffix .v,$(PCIE_BLK_FILES))) $(B).v > $(B).prj
	cd $(PCIE_ONLY) && $(ISE_ENV) $(ISE_BIN)/xst -ifn pcie_only.xst -ofn build/pcie_only.syr > build/xst.log 2>&1 || { tail -30 build/xst.log; exit 1; }

$(B).ngd: $(B).ngc pcie_only.ucf
	cd $(PCIE_ONLY) && $(ISE_ENV) $(ISE_BIN)/ngdbuild -p $(PART) -dd build -uc pcie_only.ucf build/pcie_only.ngc build/pcie_only.ngd

$(B)_map.ncd: $(B).ngd
	cd $(PCIE_ONLY) && $(ISE_ENV) $(ISE_BIN)/map -w -pr b -p $(PART) -o build/pcie_only_map.ncd build/pcie_only.ngd build/pcie_only.pcf

$(B).ncd: $(B)_map.ncd
	cd $(PCIE_ONLY) && $(ISE_ENV) $(ISE_BIN)/par -w build/pcie_only_map.ncd build/pcie_only.ncd build/pcie_only.pcf

$(B).twr: $(B).ncd
	cd $(PCIE_ONLY) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o build/pcie_only.twr build/pcie_only.ncd build/pcie_only.pcf
timing: $(B).twr

# No bitstream from a design that misses timing.
$(B).bit: $(B).twr
	grep -q '^All constraints were met' $(B)*.par || grep -q 'Timing errors: 0 ' $(B).twr
	cd $(PCIE_ONLY) && $(ISE_ENV) $(ISE_BIN)/bitgen -w build/pcie_only.ncd build/pcie_only.bit

# Load the FPGA through the Digilent JTAG-HS2. Does not build: it loads what is there.
program-hs2:
	test -f $(B).bit
	cd $(BOARD_ROOT) && $(OPENOCD) -f ml505_openocd.cfg -c "init; pld load xc5v.pld pcie_only/build/pcie_only.bit; shutdown"

# The benches, in Verilator. No Xilinx file is needed: pcie_only_tb uses the board bench's
# stand-in for the core (so it tests the top and the TLP engine, not the core), and
# pcie_probe_tb drives the probe with lane symbols and decodes it with host/pcie_probe.py.
VFLAGS := --binary --sv --timing -j 4 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTITOP
check: SHELL := /bin/bash
check: | $(BUILD_DIR)
	$(VERILATOR) $(VFLAGS) --top-module pcie_probe_tb --Mdir $(BUILD_DIR)/obj_probe -o sim $(PROBE_SOURCES) \
		$(BOARD_ROOT)/hvl/bscan_virtex5_model.sv hvl/pcie_probe_tb.sv > $(BUILD_DIR)/obj_probe.log 2>&1 || { tail -30 $(BUILD_DIR)/obj_probe.log; exit 1; }
	$(VERILATOR) $(VFLAGS) --top-module pcie_only_tb --Mdir $(BUILD_DIR)/obj_top -o sim $(TOP_SOURCES) \
		$(BOARD_ROOT)/hdl/ml505_jtag_debug.sv $(BOARD_ROOT)/hvl/bscan_virtex5_model.sv \
		$(BOARD_ROOT)/hvl/virtex5_prims_model.sv $(BOARD_ROOT)/hvl/pcie_blk_plus_model.sv hvl/pcie_only_tb.sv \
		> $(BUILD_DIR)/obj_top.log 2>&1 || { tail -30 $(BUILD_DIR)/obj_top.log; exit 1; }
	cd $(BUILD_DIR) && set -o pipefail && ./obj_probe/sim | tee probe_tb.log && grep -q 'SIMULATION PASS' probe_tb.log
	python3 hvl/check_probe_dump.py $(BUILD_DIR)/probe_dump.txt
	cd $(BUILD_DIR) && set -o pipefail && ./obj_top/sim | tee top_tb.log && grep -q 'SIMULATION PASS' top_tb.log

# The real core against a root port made from it, in ISim with ISE's encrypted models of the
# hard block and the GTP. Slow: several minutes to elaborate, then a few more to run.
UNISIMS  := $(XILINX_ISE_HOME)/verilog/src/unisims
LINK_DIR := $(BUILD_DIR)/link
link_check: $(B).v $(PCIE_BLK_DIR)/.probed
	mkdir -p $(LINK_DIR)
	python3 scripts/pcie_root_port.py $(PCIE_BLK_DIR) $(UNISIMS)/PCIE_EP.v $(LINK_DIR)/root_port
	printf 'verilog work "%s"\n' $(addprefix $(PCIE_BLK_DIR)/,$(addsuffix .v,$(PCIE_BLK_FILES))) $(B).v \
		$(addprefix $(LINK_DIR)/root_port/,root_port_x1.v pcie_ep_rp.v pcie_top_rp.v PCIE_RP.v) \
		$(PCIE_ONLY)/hvl/pcie_link_tb.v $(UNISIMS)/../glbl.v | sort -u > $(LINK_DIR)/link.prj
	cd $(LINK_DIR) && export XILINX=$(XILINX_ISE_HOME) COMPILER_PATH=$(PCIE_ONLY)/scripts/isim_cc PATH=$(ISE_BIN):$$PATH && unset LD_LIBRARY_PATH && \
		fuse -incremental -prj link.prj -L unisims_ver -L secureip -L unimacro_ver work.pcie_link_tb work.glbl -o link.exe > fuse.log 2>&1 && \
		echo 'run all' > run.tcl && ./link.exe -tclbatch run.tcl > link_tb.log 2>&1
	grep -q 'SIMULATION PASS' $(LINK_DIR)/link_tb.log

clean:
	rm -rf $(BUILD_DIR)
