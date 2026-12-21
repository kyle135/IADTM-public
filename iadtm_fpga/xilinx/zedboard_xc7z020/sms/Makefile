# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Sega Master System on the ZedBoard (Zynq-7000 XC7Z020, PL only), Vivado non-project flow.
#
#   make bit [SMS_ROM=<path>]   a cartridge (.sms, up to 512 KB), then synthesis, place
#                               and route, bitstream
#   make program                load it over the J17 ("PROG") USB-JTAG port
#   make sd_image [SD_ROM=...]  build/sd/sms_sd.img: the card for the PmodSD in JA
#   make sim_check              sim, then with a different ROM from a modelled SD card
#   make sim [SMS_ROM=<path>]   Verilator: run the top for SIM_FRAMES frames and write
#                               the VGA picture of the last one to build/sim/frame.ppm
#
# The console is iadtm_ip/units/consoles/sms, built with SMS_EXTERNAL_ROM (the cartridge
# ROM is a block RAM in the top) and SMS_EXTERNAL_PAD. The core's sms_rom_to_hex.py
# converts the cartridge into build/cart/ (padded to a power of 2, 64 KB to 512 KB), and
# build/cart/sms_zedboard_rom.svh gives the top its path and size. SMS_ROM defaults to
# the core's ball_bounce.c built with VBLANK_SYNC=1 and PSG_TONE=1 (a 16x8 ball that moves
# one pixel a frame, and a steady tone on PSG channel 0), made with SDCC. Nothing in
# build/ is committed.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
SMS_ROOT   := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(SMS_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BUILD_DIR  := $(SMS_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
VERILATOR  ?= /NAS/tools/verilator/5.052/bin/verilator
PART       := xc7z020clg484-1
TOP        := sms_zedboard_top
XDC        := $(SMS_ROOT)/syn/sms_zedboard.xdc
HW_SERVER  ?= localhost:3121
# With SDCC 4.0.0 the demo draws its first picture in frame 5
SIM_FRAMES ?= 6

SMS_CORE   := $(IP_ROOT)/units/consoles/sms
BALL_ROM   := $(BUILD_DIR)/ball_bounce_tone.sms
SMS_ROM    ?= $(BALL_ROM)
CART_DIR   := $(BUILD_DIR)/cart
ROM_TO_HEX := $(SMS_CORE)/sw/sms_tools/sms_rom_to_hex.py
RUN_DIR    := $(BUILD_DIR)/$(TOP)
DEFINES    := XILINX_VIVADO SMS_EXTERNAL_ROM SMS_EXTERNAL_PAD

# The core's file list (ALL_VERILOG_HDL_FILES), then the board's
include $(SMS_CORE)/inc/sms_filelist.mk
SOURCES := \
	$(ALL_VERILOG_HDL_FILES) \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(SMS_ROOT)/../hdl/zedboard_volume.sv \
	$(SMS_ROOT)/../hdl/zedboard_scanlines.sv \
	$(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(SMS_ROOT)/../hdl/zedboard_usb_pad.sv \
	$(SMS_ROOT)/../hdl/zedboard_sd_loader.sv \
	$(SMS_ROOT)/hdl/sms_zedboard_top.sv

BIT := $(RUN_DIR)/$(TOP).bit

.PHONY: rom cart sd_image bit program sim sim_check clean FORCE

# The default cartridge: the core's ball test, waiting for vblank each frame, with a tone
rom: $(BALL_ROM)
$(BALL_ROM): $(SMS_CORE)/sw/ball_bounce.c
	mkdir -p $(BUILD_DIR)
	cd $(BUILD_DIR) && sdcc -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 \
		-DBALL_MODE=BALL_MODE_SPRITE -DVBLANK_SYNC=1 -DPSG_TONE=1 -o ball_bounce_tone.ihx $<
	objcopy -Iihex -Obinary $(BUILD_DIR)/ball_bounce_tone.ihx $@

# rom.txt names the ROM the cartridge was made from and its SHA-256; it changes (and the
# cartridge is remade) only when either does. SMS_ROM stays out of make's prerequisites
# (except the default ball ROM, which make builds), so its path may contain spaces.
$(CART_DIR)/rom.txt: FORCE $(filter $(BALL_ROM),$(SMS_ROM))
	mkdir -p $(CART_DIR)
	test -f "$(SMS_ROM)" || { echo "SMS_ROM not found: $(SMS_ROM)"; exit 1; }
	id="$(SMS_ROM) $$(sha256sum < "$(SMS_ROM)")"; \
	echo "$$id" | cmp -s - $@ || echo "$$id" > $@

$(CART_DIR)/sms_zedboard_rom.svh: $(CART_DIR)/rom.txt $(ROM_TO_HEX)
	python3 $(ROM_TO_HEX) "$(SMS_ROM)" --output $(CART_DIR)/sms_rom.hex
	bytes=$$(grep -c . $(CART_DIR)/sms_rom.hex); \
	printf '`define SMS_ZED_ROM_HEX "%s"\n`define SMS_ZED_ROM_BYTES %d\n' \
		"$(CART_DIR)/sms_rom.hex" $$bytes > $@

cart: $(CART_DIR)/sms_zedboard_rom.svh

# The SD card image (tag SMS): SD_ROM (default SMS_ROM) as one file at offset 0
SD_ROM ?= $(SMS_ROM)
SD_IMG := $(BUILD_DIR)/sd/sms_sd.img
sd_image: $(filter $(BALL_ROM),$(SD_ROM))
	mkdir -p $(BUILD_DIR)/sd
	python3 $(SMS_ROOT)/../sw/zedboard_sd_image.py $(SD_IMG) SMS "$(SD_ROM)@0"

bit: cart
	mkdir -p $(RUN_DIR)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(CART_DIR) $(ALL_VERILOG_INCLUDE) > $(BUILD_DIR)/includes.f
	cd $(RUN_DIR) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) $(DEFINES)

program:
	cd $(RUN_DIR) && $(VIVADO) -source $(IP_ROOT)/tools/run_xilinx_program.tcl \
		-tclargs $(BIT) $(PART) $(HW_SERVER)

# Verilator run of the whole top (behavioural 25 MHz clock, no MMCM)
sim: cart
	rm -rf $(BUILD_DIR)/sim; mkdir -p $(BUILD_DIR)/sim
	$(VERILATOR) -sv --timing --binary -O3 -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style \
		--top-module sms_zedboard_tb -I$(CART_DIR) $(addprefix -I,$(ALL_VERILOG_INCLUDE)) \
		--Mdir $(BUILD_DIR)/sim/obj_dir -DSMS_EXTERNAL_ROM -DSMS_EXTERNAL_PAD \
		$(SMS_ROOT)/../hvl/zedboard_sd_card_model.sv \
		$(SMS_ROOT)/hvl/sms_zedboard_tb.sv $(SOURCES) > $(BUILD_DIR)/sim/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(BUILD_DIR)/sim/build.log; exit 1; }
	cd $(BUILD_DIR)/sim && ./obj_dir/Vsms_zedboard_tb +frames=$(SIM_FRAMES) +ppm=frame.ppm \
		$(if $(filter $(BALL_ROM),$(SMS_ROM)),+tone)

# sim, then the static-background ball (no tone) from an SD card image over the built-in
# ROM: the card's ROM must be in the block RAM, and the picture as before
SD_TEST_ROM := $(BUILD_DIR)/ball_static.sms
$(SD_TEST_ROM): $(SMS_CORE)/sw/ball_bounce.c
	mkdir -p $(BUILD_DIR)/static
	cd $(BUILD_DIR)/static && sdcc -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 \
		-DBALL_MODE=BALL_MODE_STATIC_BG -DVBLANK_SYNC=1 -o ball_static.ihx $<
	objcopy -Iihex -Obinary $(BUILD_DIR)/static/ball_static.ihx $@
sim_check: sim $(SD_TEST_ROM)
	$(MAKE) sd_image SD_ROM=$(SD_TEST_ROM)
	cd $(BUILD_DIR)/sim && ./obj_dir/Vsms_zedboard_tb +frames=$(SIM_FRAMES) +SD=$(SD_IMG) +SDROM=$(SD_TEST_ROM)

clean:
	rm -rf $(BUILD_DIR)
