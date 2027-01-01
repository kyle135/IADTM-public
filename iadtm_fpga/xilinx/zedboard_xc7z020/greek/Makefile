# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Greek on the ZedBoard (Zynq-7000 XC7Z020; the PS only for its DDR), Vivado non-project flow.
#
#   make bit        synthesis, place and route, bitstream
#   make program    ps7_init (the DDR), the scene into the DDR, the bitstream, over the J17
#                   ("PROG") USB-JTAG port (xsdb)
#   make budget_board   the sprite engine's own count of its clocks, in 101 scenes of its clock budget, held against
#                   the budget: loads sw/budget, waits for a minute and reads the results back. BIT=<file> for another bitstream
#   make sim        Verilator: the board's top for two pictures of the demo, which needs no DDR
#
# The console is iadtm_ip/units/consoles/greek. PROGRAM=scene (as it is) plays the recorded fight
# from DDR; PROGRAM=demo is the first demo, all on chip.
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
PROGRAM    ?= scene
HEX        := $(CORE)/sw/greek_$(PROGRAM).hex
SCENE      := $(CORE)/build/scene/scene.bin
ZED_ROOT   := $(abspath $(BOARD_ROOT)/..)
XSDB       ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT   ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
RUN_DIR    := $(BUILD_DIR)/$(TOP)
BIT        := $(RUN_DIR)/$(TOP).bit

include $(CORE)/inc/greek_filelist.mk
include $(IP_ROOT)/units/peripheral/adau1761/inc/adau1761_filelist.mk
SOURCES    := $(sort $(ALL_VERILOG_HDL_FILES)) $(addprefix $(ZED_ROOT)/hdl/, zedboard_ps7_hp0.sv zedboard_volume.sv zedboard_scanlines.sv zedboard_dither.sv zedboard_usb_pad.sv) \
              $(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) $(BOARD_ROOT)/hdl/$(TOP).sv
INCLUDES   := $(BUILD_DIR) $(sort $(ALL_VERILOG_INCLUDE))

.PHONY: bit program budget_board sim clean FORCE

$(BUILD_DIR)/greek_zedboard_hex.svh: $(HEX) FORCE
	mkdir -p $(RUN_DIR)
	echo '`define GREEK_ZED_HEX "$(HEX)"' > $@

bit: $(BUILD_DIR)/greek_zedboard_hex.svh
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(BUILD_DIR)/includes.f
	cd $(RUN_DIR) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) XILINX_VIVADO

$(SCENE):
	$(MAKE) --no-print-directory -C $(CORE) scene

program: $(SCENE)
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(SCENE)@0x10000000

# 4 words, then 2 for each of 101 scenes' 32 pictures
budget_board:
	$(MAKE) --no-print-directory -C $(CORE) budget
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(CORE)/build/budget/budget.bin@0x10000000
	sleep 75
	mkdir -p $(BUILD_DIR)
	$(XSDB) $(ZED_ROOT)/tcl/ps7_read_ddr.tcl $(BUILD_DIR)/budget_board.bin 0x10080000 6468 $(HW_SERVER)
	python3 $(CORE)/sw/budget/budget_scenes.py check $(BUILD_DIR)/budget_board.bin

sim:
	mkdir -p $(BUILD_DIR)/sim
	echo '`define GREEK_ZED_HEX "$(CORE)/sw/greek_demo.hex"' > $(BUILD_DIR)/sim/greek_zedboard_hex.svh
	$(VERILATOR) -sv --timing --binary -O3 -j 4 -Wno-fatal -Wno-lint -Wno-style \
		--top-module greek_zedboard_tb -I$(BUILD_DIR)/sim $(addprefix -I,$(INCLUDES)) --Mdir $(BUILD_DIR)/sim/obj_dir \
		$(SOURCES) $(BOARD_ROOT)/hvl/greek_zedboard_tb.sv > $(BUILD_DIR)/sim/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(BUILD_DIR)/sim/build.log; exit 1; }
	cd $(BUILD_DIR)/sim && ./obj_dir/Vgreek_zedboard_tb | tee sim.log && grep -q '^PASS' sim.log

clean:
	rm -rf $(BUILD_DIR)
