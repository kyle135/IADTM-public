# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Greek on the ZedBoard (Zynq-7000 XC7Z020, PL only), Vivado non-project flow.
#
#   make bit        synthesis, place and route, bitstream
#   make program    load it over the J17 ("PROG") USB-JTAG port
#   make sim        Verilator: the board's top for two pictures
#
# The console is iadtm_ip/units/consoles/greek, and its sw/greek_demo.hex the program.
# Nothing in build/ is committed.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
BOARD_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BUILD_DIR  := $(BOARD_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
VERILATOR  ?= /NAS/tools/verilator/5.052/bin/verilator
PART       := xc7z020clg484-1
TOP        := greek_zedboard_top
XDC        := $(BOARD_ROOT)/syn/greek_zedboard.xdc
HW_SERVER  ?= localhost:3121
CORE       := $(IP_ROOT)/units/consoles/greek
HEX        := $(CORE)/sw/greek_demo.hex
RUN_DIR    := $(BUILD_DIR)/$(TOP)
BIT        := $(RUN_DIR)/$(TOP).bit

include $(CORE)/inc/greek_filelist.mk
SOURCES    := $(sort $(ALL_VERILOG_HDL_FILES)) $(BOARD_ROOT)/hdl/$(TOP).sv
INCLUDES   := $(BUILD_DIR) $(sort $(ALL_VERILOG_INCLUDE))

.PHONY: bit program sim clean

$(BUILD_DIR)/greek_zedboard_hex.svh: $(HEX)
	mkdir -p $(RUN_DIR)
	echo '`define GREEK_ZED_HEX "$(HEX)"' > $@

bit: $(BUILD_DIR)/greek_zedboard_hex.svh
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(BUILD_DIR)/includes.f
	cd $(RUN_DIR) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) XILINX_VIVADO

program:
	cd $(RUN_DIR) && $(VIVADO) -source $(IP_ROOT)/tools/run_xilinx_program.tcl \
		-tclargs $(BIT) $(PART) $(HW_SERVER)

sim: $(BUILD_DIR)/greek_zedboard_hex.svh
	mkdir -p $(BUILD_DIR)/sim
	$(VERILATOR) -sv --timing --binary -O3 -j 4 -Wno-fatal -Wno-lint -Wno-style \
		--top-module greek_zedboard_tb $(addprefix -I,$(INCLUDES)) --Mdir $(BUILD_DIR)/sim/obj_dir \
		$(SOURCES) $(BOARD_ROOT)/hvl/greek_zedboard_tb.sv > $(BUILD_DIR)/sim/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(BUILD_DIR)/sim/build.log; exit 1; }
	cd $(BUILD_DIR)/sim && ./obj_dir/Vgreek_zedboard_tb | tee sim.log && grep -q '^PASS' sim.log

clean:
	rm -rf $(BUILD_DIR)
