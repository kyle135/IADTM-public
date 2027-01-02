# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Greek on the ZedBoard (Zynq-7000 XC7Z020; the PS only for its DDR), Vivado non-project flow.
#
#   make bit        synthesis, place and route, bitstream
#   make program    ps7_init (the DDR), the scene into the DDR, the bitstream, over the J17
#                   ("PROG") USB-JTAG port (xsdb)
#   make send       the scene over Ethernet, in about two seconds (../net): Greek is held in reset meanwhile, keeps its bitstream and
#                   starts again. If the loader isn't running on the board's ARM, make loader comes first
#   make send_bit   the bitstream BIT and the scene over Ethernet, without JTAG: what runs goes on until the bitstream is there and right.
#                   SCENE= (empty): the bitstream alone, and the console starts with what the DDR has
#   make loader     resets the board and starts the loader and the bitstream over J17; Greek waits in reset. About 20 s
#   make boot       build/boot/BOOT.BIN for an SD card in J12 (../boot has the jumpers): the board starts the bitstream BIT and the scene by itself, without
#                   a PC, and the loader with them, so make send and make send_bit work at once. SCENE= (empty): Greek waits for a game over Ethernet
#   make reset_check   Greek's DDR test over Ethernet, TIMES times (100) while it runs: does a reset in the middle of a write do harm? After make loader. RELOAD=1: the bitstream BIT each time too
#   make budget_board   the sprite engine's own count of its clocks, in 101 scenes of its clock budget, held against
#                   the budget: loads sw/budget, waits for a minute and reads the results back. BIT=<file> for another bitstream
#   make measure_board  Charon as it measures how much the SH-2 and the triangle engine slow the sprites: loads it, waits for the end
#                   of its tour through the fullest places and says what came out. After that it can be played, and is measured too:
#   make measure_read   what it has measured by now. BIT=<file> as above
#                   All three over Ethernet; JTAG=1: over J17 alone, as before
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

# What goes into the DDR is packed first and unpacked on the board, which takes the cable about a quarter of the time.
# PACK=0: as it is
PACK       ?= 1
ifeq ($(PACK),0)
load_ddr    = $(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(1)
else
define load_ddr
	$(MAKE) --no-print-directory -C $(ZED_ROOT)/unpack
	python3 $(ZED_ROOT)/unpack/ps7_pack.py $(BUILD_DIR)/ddr.packed $(1)
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(BUILD_DIR)/ddr.packed@0x0
endef
endif

include $(CORE)/inc/greek_filelist.mk
include $(IP_ROOT)/units/peripheral/adau1761/inc/adau1761_filelist.mk
SOURCES    := $(sort $(ALL_VERILOG_HDL_FILES)) $(addprefix $(ZED_ROOT)/hdl/, zedboard_ps7_hp0.sv zedboard_volume.sv zedboard_scanlines.sv zedboard_dither.sv zedboard_usb_pad.sv) \
              $(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) $(BOARD_ROOT)/hdl/$(TOP).sv
INCLUDES   := $(BUILD_DIR) $(sort $(ALL_VERILOG_INCLUDE))

.PHONY: bit program send send_bit loader boot reset_check budget_board measure_board measure_read sim clean FORCE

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
	$(call load_ddr,$(SCENE)@0x10000000)

# BOARD=<address>[:<port>] if it isn't at its usual address
BOARD      ?= 192.168.77.2
NET         = python3 $(ZED_ROOT)/net/ps7_net.py --board $(BOARD)
send: $(SCENE)
	@$(NET) --patience 1 hello 2> /dev/null || { echo "no loader at $(BOARD): starting it over JTAG"; $(MAKE) --no-print-directory loader; }
	$(NET) send $(SCENE)@10000000
send_bit: $(SCENE)
	$(NET) send $(BIT) $(if $(SCENE),$(SCENE)@10000000)
loader:
	$(MAKE) --no-print-directory -C $(ZED_ROOT)/net
	$(XSDB) $(ZED_ROOT)/tcl/ps7_net.tcl $(ZED_ROOT)/net/build/ps7_net.elf $(PS7_INIT) $(HW_SERVER) $(BIT)

boot: $(SCENE)
	$(MAKE) --no-print-directory -C $(ZED_ROOT)/net card
	$(MAKE) --no-print-directory -C $(ZED_ROOT)/boot image BIT="$(abspath $(BIT))" OUT=$(BUILD_DIR)/boot/BOOT.BIN \
		APP=$(ZED_ROOT)/net/build/ps7_net_card$(if $(SCENE),,_wait).elf IMAGES="$(if $(SCENE),$(abspath $(SCENE))@0x10000000)"

TIMES      ?= 100
reset_check:
	$(MAKE) --no-print-directory -C $(CORE) ddrtest
	$(XSDB) $(ZED_ROOT)/tcl/ps7_net_resets.tcl $(CORE)/build/ddrtest/ddrtest.bin $(TIMES) $(BOARD) $(HW_SERVER) $(if $(RELOAD),$(BIT))

# The measuring programs: load_run loads the bitstream and a file@address, read_ddr puts words into a file: $(1), from $(2) on, $(3) words
ifeq ($(JTAG),1)
load_run    = $(call load_ddr,$(1))
read_ddr    = $(XSDB) $(ZED_ROOT)/tcl/ps7_read_ddr.tcl $(1) $(2) $(3) $(HW_SERVER)
else
define load_run
	@$(NET) --patience 1 hello --all 2> /dev/null || { echo "no loader at $(BOARD), or an older one: starting it over JTAG"; $(MAKE) --no-print-directory loader; }
	$(NET) send $(BIT) $(1)
endef
read_ddr    = $(NET) read $(1)@$(2)+$$((4 * $(3)))
endif

# 4 words, then 2 for each of 101 scenes' 32 pictures
budget_board:
	$(MAKE) --no-print-directory -C $(CORE) budget
	$(call load_run,$(CORE)/build/budget/budget.bin@0x10000000)
	sleep 75
	mkdir -p $(BUILD_DIR)
	$(call read_ddr,$(BUILD_DIR)/budget_board.bin,0x10080000,6468)
	python3 $(CORE)/sw/budget/budget_scenes.py check $(BUILD_DIR)/budget_board.bin

# What it writes: 8 words at H'7BFFFE0 of the SH-2, the third of them 0 until the tour is over; then 16 words a record from H'7C00000 on
MEASURE_HEAD = $(call read_ddr,$(BUILD_DIR)/measure_head.bin,0x13BFFFE0,8) > $(BUILD_DIR)/measure_read.log
measure_board:
	$(MAKE) --no-print-directory -C $(CORE) measure
	mkdir -p $(BUILD_DIR)
	$(call load_run,$(CORE)/build/measure/measure.bin@0x10000000)
	for n in $$(seq 20); do sleep 15; $(MEASURE_HEAD) || exit 1; [ "$$(od -An -tu4 -j8 -N4 $(BUILD_DIR)/measure_head.bin | tr -d ' ')" = 0 ] || break; done
	$(MAKE) --no-print-directory measure_read
measure_read:
	mkdir -p $(BUILD_DIR)
	$(MEASURE_HEAD)
	n=$$(od -An -tu4 -j4 -N4 $(BUILD_DIR)/measure_head.bin | tr -d ' '); [ "$$n" -gt 0 ] && [ "$$n" -le 65536 ] && \
	    $(call read_ddr,$(BUILD_DIR)/measure_records.bin,0x13C00000,$$((16 * n))) >> $(BUILD_DIR)/measure_read.log
	python3 $(CORE)/sw/charon/charon_measure.py $(BUILD_DIR)/measure_head.bin $(BUILD_DIR)/measure_records.bin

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
