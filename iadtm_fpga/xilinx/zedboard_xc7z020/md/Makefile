# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Mega Drive on the ZedBoard (Zynq-7000 XC7Z020; the PS only for its DDR), Vivado
# non-project flow.
#
#   make bit                     synthesis, place and route, bitstream (timing must be met)
#   make program [MD_ROM=<path>] ps7_init (the DDR), the cartridge into the DDR, the
#                                bitstream, ps7_post_config: xsdb over J17 ("PROG")
#   make sim [SIM_FRAMES=n]      Verilator: md_zed_core with a modelled DDR holding the
#                                demo cartridge; build/sim/frame.ppm is the last frame
#   make sim_check               sim, then from an SD card image, with BTNR held, with no
#                                descriptor
#   make sd_image [MD_ROM=...]   build/sd/md_sd.img: the card for the PmodSD in JA
#   make cart [MD_ROM=<path>]    the two DDR files only (build/cart/)
#
# The core is iadtm_ip/units/consoles/md. MD_ROM is a raw cartridge image (.bin, .md or
# .gen, up to 4 MB); without it the cartridge is sw/md_zed_demo.s, assembled with
# mot_68000's vasm. ROMs are not stored here, and nothing in build/ is committed.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
MD_ROOT    := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(MD_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
ZED_ROOT   := $(abspath $(MD_ROOT)/..)
BUILD_DIR  := $(MD_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
XSDB       ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT   ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
PART       := xc7z020clg484-1
TOP        := md_zedboard_top
XDC        := $(MD_ROOT)/syn/md_zedboard.xdc
HW_SERVER  ?= localhost:3121
RUN_DIR    := $(BUILD_DIR)/$(TOP)
BIT        := $(RUN_DIR)/$(TOP).bit
DEFINES    := XILINX_VIVADO
SIM_FRAMES ?= 6

CART_BASE  := 0x10000000
DESC_BASE  := 0x10400000
CART_DIR   := $(BUILD_DIR)/cart
DEMO_ROM   := $(BUILD_DIR)/md_zed_demo.bin
MD_ROM     ?= $(DEMO_ROM)
VASM       ?= $(IP_ROOT)/units/cpu/mot_68000/sw/bin/vasm

# The core's file list (ALL_VERILOG_HDL_FILES), then the board's
include $(IP_ROOT)/units/consoles/md/inc/md_filelist.mk
USB_PAD := $(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(ZED_ROOT)/hdl/zedboard_usb_pad.sv
CORE_SOURCES := \
	$(ALL_VERILOG_HDL_FILES) \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(ZED_ROOT)/hdl/zedboard_volume.sv \
	$(ZED_ROOT)/hdl/zedboard_scanlines.sv \
	$(USB_PAD) \
	$(ZED_ROOT)/hdl/zedboard_sd_loader.sv \
	$(ZED_ROOT)/hdl/zedboard_ddr_writer.sv \
	$(MD_ROOT)/hdl/md_ddr_cart.sv \
	$(MD_ROOT)/hdl/md_vga_doubler.sv \
	$(MD_ROOT)/hdl/md_zed_core.sv
SOURCES := $(CORE_SOURCES) \
	$(ZED_ROOT)/hdl/zedboard_ps7_hp0.sv \
	$(MD_ROOT)/hdl/md_zedboard_top.sv

.PHONY: rom cart sd_image bit program boot sim sim_check clean FORCE

# The demo cartridge
rom: $(DEMO_ROM)
$(DEMO_ROM): $(MD_ROOT)/sw/md_zed_demo.s
	mkdir -p $(BUILD_DIR)
	$(VASM) -Fbin -m68000 -no-opt -quiet -L $(BUILD_DIR)/md_zed_demo.lst -o $@ $<

# The two files xsdb writes into the DDR. MD_ROM stays out of make's prerequisites (except
# the demo, which make builds), so its path may contain spaces.
cart: $(filter $(DEMO_ROM),$(MD_ROM)) FORCE
	mkdir -p $(CART_DIR)
	python3 $(MD_ROOT)/sw/md_cart_image.py "$(MD_ROM)" $(CART_DIR)/rom.bin $(CART_DIR)/desc.bin

# The SD card image (tag MD): write it raw to a card for the PmodSD in JA
SD_IMG := $(BUILD_DIR)/sd/md_sd.img
sd_image: cart
	mkdir -p $(BUILD_DIR)/sd
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(SD_IMG) MD \
		$(CART_DIR)/rom.bin@$(CART_BASE) $(CART_DIR)/desc.bin@$(DESC_BASE)

bit:
	mkdir -p $(RUN_DIR)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(ALL_VERILOG_INCLUDE) > $(BUILD_DIR)/includes.f
	cd $(RUN_DIR) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) $(DEFINES)

program: cart
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) \
		$(CART_DIR)/rom.bin@$(CART_BASE) $(CART_DIR)/desc.bin@$(DESC_BASE)

# BOOT.BIN for the board's own SD slot (J12), instead of make program at each power-up: the
# same bitstream and DDR files, loaded by the FSBL (../boot)
boot: cart
	$(MAKE) --no-print-directory -C $(ZED_ROOT)/boot image BIT="$(BIT)" OUT=$(BUILD_DIR)/boot/BOOT.BIN \
		IMAGES="$(CART_DIR)/rom.bin@$(CART_BASE) $(CART_DIR)/desc.bin@$(DESC_BASE)"

# md_zed_core with the modelled DDR (no MMCM, PS7 or ODDR)
SIM_DIR := $(BUILD_DIR)/sim
SIM_BIN := $(SIM_DIR)/obj_dir/Vmd_zed_core_tb
SIM_HVL := $(ZED_ROOT)/snes/hvl/axi3_ddr_model.sv $(ZED_ROOT)/hvl/zedboard_sd_card_model.sv \
	$(ZED_ROOT)/hvl/zedboard_axi_write_model.sv
$(SIM_BIN): $(CORE_SOURCES) $(MD_ROOT)/hvl/md_zed_core_tb.sv $(SIM_HVL)
	mkdir -p $(SIM_DIR)
	$(VERILATOR) -sv --timing --binary -O3 -j $(VERILATOR_BUILD_JOBS) \
		-Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		--top-module md_zed_core_tb $(addprefix -I,$(ALL_VERILOG_INCLUDE)) \
		--Mdir $(SIM_DIR)/obj_dir $(SIM_HVL) \
		$(MD_ROOT)/hvl/md_zed_core_tb.sv $(CORE_SOURCES) > $(SIM_DIR)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(SIM_DIR)/build.log; exit 1; }

sim: cart $(SIM_BIN)
	cd $(SIM_DIR) && ./obj_dir/Vmd_zed_core_tb +ROM=$(CART_DIR)/rom.bin +DESC=$(CART_DIR)/desc.bin \
		+frames=$(SIM_FRAMES) +ppm=frame.ppm

sim_check: sim sd_image
	cd $(SIM_DIR) && ./obj_dir/Vmd_zed_core_tb +SD=$(SD_IMG) +ROM=$(CART_DIR)/rom.bin +frames=$(SIM_FRAMES)
	cd $(SIM_DIR) && ./obj_dir/Vmd_zed_core_tb +ROM=$(CART_DIR)/rom.bin +DESC=$(CART_DIR)/desc.bin \
		+frames=9 +right=3
	cd $(SIM_DIR) && ./obj_dir/Vmd_zed_core_tb +ROM=$(CART_DIR)/rom.bin +nodesc

clean:
	rm -rf $(BUILD_DIR)
