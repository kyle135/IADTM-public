# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# ZedBoard SD card sampling scan (BUG-101): where in SCLK's period the card in JA changes
# MISO. Vivado non-project flow, as ../s32x.
#
#   make bit                 synthesis, place and route, bitstream
#   make program             ps7_init, the bitstream, ps7_post_config: xsdb over J17 ("PROG");
#                            the scan starts by itself, with SCLK at 5.56 MHz
#   make read [HALF=n]       the results over the same cable (sw/sd_scan_read.tcl); with HALF
#                            (2 to 16) a new scan at 100 / (2 HALF) MHz first
#   make sim_check           Verilator: the scan against the card model with MISO after the
#                            fall and after the rise, at two clock speeds
#
# The card is only read (blocks 0 to 63). Power-cycle the board first if a game was
# reading the card (BUG-100).
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
SCAN_ZED   := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(SCAN_ZED)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
ZED_ROOT   := $(abspath $(SCAN_ZED)/..)
BUILD_DIR  := $(SCAN_ZED)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
XSDB       ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT   ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
PART       := xc7z020clg484-1
TOP        := zedboard_sd_scan_top
XDC        := $(SCAN_ZED)/syn/zedboard_sd_scan.xdc
HW_SERVER  ?= localhost:3121
RUN_DIR    := $(BUILD_DIR)/$(TOP)
BIT        := $(RUN_DIR)/$(TOP).bit
HALF       ?=

SOURCES := $(ZED_ROOT)/hdl/zedboard_ps7_hp0.sv $(SCAN_ZED)/hdl/zedboard_sd_scan.sv \
	$(SCAN_ZED)/hdl/zedboard_sd_scan_top.sv

.PHONY: bit program read sim_check clean

bit:
	mkdir -p $(RUN_DIR)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	: > $(BUILD_DIR)/includes.f
	cd $(RUN_DIR) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) XILINX_VIVADO

program:
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER)

read:
	$(XSDB) $(SCAN_ZED)/sw/sd_scan_read.tcl $(HW_SERVER) $(HALF)

# The scan against zedboard_sd_card_model with real CRCs: MISO 2 and 37 ns after SCLK falls,
# and 45 ns after it rises, at half 9 (5.56 MHz); 25 ns after the fall at half 4; a v1 card
SIM_DIR := $(BUILD_DIR)/sim
SIM     := cd $(SIM_DIR) && ./obj_dir/sim +SD=card.img +CRC16
sim_check:
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --binary --timing -sv -Wno-fatal -Wno-TIMESCALEMOD -j 2 --top-module zedboard_sd_scan_tb \
		--Mdir $(SIM_DIR)/obj_dir -o sim $(SCAN_ZED)/hdl/zedboard_sd_scan.sv \
		$(ZED_ROOT)/hvl/zedboard_sd_card_model.sv $(SCAN_ZED)/hvl/zedboard_sd_scan_tb.sv \
		> $(SIM_DIR)/build.log 2>&1 || { grep -m10 %Error $(SIM_DIR)/build.log; exit 1; }
	head -c 4096 /dev/urandom > $(SIM_DIR)/card.img
	set -o pipefail; $(SIM) +MISO_DLY=2           | tee $(SIM_DIR)/fall2.log   | grep -E '^(PASS|FAIL)'; grep -q '^PASS' $(SIM_DIR)/fall2.log
	set -o pipefail; $(SIM) +MISO_DLY=37          | tee $(SIM_DIR)/fall37.log  | grep -E '^(PASS|FAIL)'; grep -q '^PASS' $(SIM_DIR)/fall37.log
	set -o pipefail; $(SIM) +MISO_RISE=45         | tee $(SIM_DIR)/rise45.log  | grep -E '^(PASS|FAIL)'; grep -q '^PASS' $(SIM_DIR)/rise45.log
	set -o pipefail; $(SIM) +MISO_DLY=25 +HALF=4  | tee $(SIM_DIR)/fall25h4.log | grep -E '^(PASS|FAIL)'; grep -q '^PASS' $(SIM_DIR)/fall25h4.log
	set -o pipefail; $(SIM) +MISO_RISE=45 +sd_v1  | tee $(SIM_DIR)/rise45v1.log | grep -E '^(PASS|FAIL)'; grep -q '^PASS' $(SIM_DIR)/rise45v1.log

clean:
	rm -rf $(BUILD_DIR)
