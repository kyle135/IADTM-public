#----------------------------------------------------------------------------------------
# NES on the ZedBoard (Zynq-7000 XC7Z020, PL only), Vivado non-project flow.
#
#   make bit NES_ROM=<path>     a cartridge (.nes, mappers 0-5 and 7, PRG ROM up to
#                               256 KB, CHR ROM up to 128 KB), then synthesis, place and
#                               route, bitstream
#   make program                load it over the J17 ("PROG") USB-JTAG port
#   make sim NES_ROM=<path>     Verilator: run the top for SIM_FRAMES frames and write
#                               the VGA scanout of the last one to build/sim/frame.ppm
#
# The console is iadtm_ip/units/consoles/nes, built with NES_EXTERNAL_PRG (the PRG ROM
# is a block RAM in the top), NES_SYNC_CHR (the CHR ROM in two synchronous pattern
# planes) and NES_FRAME_BUFFER. nes_ines_to_cart.py converts the cartridge into
# build/cart/. The core's sources are copied to build/nes_src/ with the cartridge's
# include files laid over its tracked ones, so the tracked files stay as they are. The
# CHR planes (nes_chr_lo.hex, nes_chr_hi.hex) are written by scripts/
# chr_init_to_hex.py into build/nes_src/ and the Vivado run directory, where the core's
# $readmemh finds them. Nothing in build/ is committed.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
NES_ROOT   := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(NES_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BUILD_DIR  := $(NES_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO    := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
VERILATOR ?= /NAS/tools/verilator/5.052/bin/verilator
PART      := xc7z020clg484-1
TOP       := nes_zedboard_top
XDC       := $(NES_ROOT)/syn/nes_zedboard.xdc
HW_SERVER ?= localhost:3121
NES_ROM   ?= $(IP_ROOT)/units/consoles/nes/sw/out/hello_nes.nes
SIM_FRAMES ?= 4

NES_HDL  := $(IP_ROOT)/units/consoles/nes/hdl
NES_SRC  := $(BUILD_DIR)/nes_src
CART_DIR := $(BUILD_DIR)/cart
CART_GEN := $(IP_ROOT)/units/consoles/nes/sw/nes_tools/nes_ines_to_cart.py
CHR_HEX  := $(NES_ROOT)/scripts/chr_init_to_hex.py
RUN_DIR  := $(BUILD_DIR)/$(TOP)
DEFINES  := XILINX_VIVADO NES_EXTERNAL_PRG NES_SYNC_CHR NES_FRAME_BUFFER

MATH := $(IP_ROOT)/units/math
OTHER_SOURCES := \
	$(sort $(wildcard $(IP_ROOT)/units/cpu/mos_6502/hdl/*.sv)) \
	$(MATH)/hdl/math_common_pkg.sv \
	$(MATH)/fixed_point/hdl/fixed_point_add_subtract.sv \
	$(MATH)/fixed_point/hdl/fixed_point_shift_rotate.sv \
	$(sort $(wildcard $(MATH)/fixed_point/add/hdl/*.sv)) \
	$(MATH)/fixed_point/shift_rotate/hdl/shift_rotate.sv \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(NES_ROOT)/../hdl/zedboard_volume.sv \
	$(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(NES_ROOT)/../hdl/zedboard_usb_pad.sv \
	$(NES_ROOT)/hdl/nes_frame_buffer.sv \
	$(NES_ROOT)/hdl/nes_palette.sv \
	$(NES_ROOT)/hdl/nes_zedboard_top.sv
# The core's modules, from the copy (its testbench-only reference models left out)
CORE_SOURCES = $(filter-out %/nes_2c02_reference.sv,$(sort $(wildcard $(NES_SRC)/*.sv)))

BIT := $(RUN_DIR)/$(TOP).bit

.PHONY: cart bit program sim clean FORCE

# rom.txt names the ROM the cartridge was made from and its SHA-256; it changes (and the
# cartridge is remade) only when either does. NES_ROM stays out of make's prerequisites,
# so its path may contain spaces.
$(CART_DIR)/rom.txt: FORCE
	mkdir -p $(CART_DIR)
	test -f "$(NES_ROM)" || { echo "NES_ROM not found: $(NES_ROM)"; exit 1; }
	id="$(NES_ROM) $$(sha256sum < "$(NES_ROM)")"; \
	echo "$$id" | cmp -s - $@ || echo "$$id" > $@

$(CART_DIR)/nes_cart_data.svh: $(CART_DIR)/rom.txt $(CART_GEN)
	python3 $(CART_GEN) "$(NES_ROM)" --output $@ --manifest $(CART_DIR)/manifest.txt

# The core's sources with the cartridge laid over them, the CHR planes, and the top's
# PRG ROM header (the image's path and size).
$(NES_SRC)/.stamp: $(CART_DIR)/nes_cart_data.svh $(wildcard $(NES_HDL)/*.sv $(NES_HDL)/*.svh) $(CHR_HEX)
	rm -rf $(NES_SRC); mkdir -p $(NES_SRC) $(RUN_DIR)
	cp $(NES_HDL)/*.sv $(NES_HDL)/*.svh $(NES_SRC)/
	cp $(CART_DIR)/*.svh $(CART_DIR)/nes_prg_data.hex $(NES_SRC)/
	python3 $(CHR_HEX) $(CART_DIR)/nes_chr_rom_init.svh $(CART_DIR)/nes_cart_data.svh \
		$(NES_SRC)/nes_chr_rom_data.hex $(NES_SRC)/nes_chr_lo.hex $(NES_SRC)/nes_chr_hi.hex
	cp $(NES_SRC)/nes_chr_lo.hex $(NES_SRC)/nes_chr_hi.hex $(NES_SRC)/nes_prg_data.hex $(RUN_DIR)/
	bytes=$$(grep -c . $(CART_DIR)/nes_prg_data.hex); \
	if (( bytes > 262144 )); then echo "PRG ROM of $$bytes bytes: at most 256 KB fit"; exit 1; fi; \
	printf '`define NES_ZED_PRG_HEX "%s"\n`define NES_ZED_PRG_BYTES %d\n' \
		"$(CART_DIR)/nes_prg_data.hex" $$bytes > $(NES_SRC)/nes_zedboard_rom.svh
	touch $@

cart: $(NES_SRC)/.stamp

bit: cart
	printf '%s\n' $(CORE_SOURCES) $(OTHER_SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(NES_SRC) > $(BUILD_DIR)/includes.f
	cd $(RUN_DIR) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) $(DEFINES)

program:
	cd $(RUN_DIR) && $(VIVADO) -source $(IP_ROOT)/tools/run_xilinx_program.tcl \
		-tclargs $(BIT) $(PART) $(HW_SERVER)

# Verilator smoke run of the whole top (behavioural clock, no MMCM). The bench runs in
# build/sim, where the CHR plane images are copied.
sim: cart
	rm -rf $(BUILD_DIR)/sim; mkdir -p $(BUILD_DIR)/sim
	cp $(NES_SRC)/nes_chr_lo.hex $(NES_SRC)/nes_chr_hi.hex $(BUILD_DIR)/sim/
	$(VERILATOR) -sv --timing --binary -O3 -j 8 -Wno-fatal -Wno-lint -Wno-style \
		--top-module nes_zedboard_tb -I$(NES_SRC) --Mdir $(BUILD_DIR)/sim/obj_dir \
		-DNES_EXTERNAL_PRG -DNES_SYNC_CHR -DNES_FRAME_BUFFER \
		$(NES_ROOT)/hvl/nes_zedboard_tb.sv $(CORE_SOURCES) $(OTHER_SOURCES) > $(BUILD_DIR)/sim/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(BUILD_DIR)/sim/build.log; exit 1; }
	cd $(BUILD_DIR)/sim && ./obj_dir/Vnes_zedboard_tb +frames=$(SIM_FRAMES) +ppm=frame.ppm

clean:
	rm -rf $(BUILD_DIR)
