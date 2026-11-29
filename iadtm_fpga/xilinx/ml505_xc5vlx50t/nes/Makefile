# ML505 (XC5VLX50T): the NES console (iadtm_ip/units/consoles/nes) as its own image.
#
#   make bit           sv2v, XST, NGDBuild, MAP, PAR, TRCE and BitGen into build/
#   make program-hs2   load build/ml505_nes.bit through a Digilent JTAG-HS2
#
# The cartridge is NES_ROM (an iNES file, mappers 0/1/2/3/4/7; default the repo's
# hello_nes.nes). The core's nes_ines_to_cart.py converts it into build/cart/. sv2v
# looks for an include beside the including file before the -I directories, so the
# core's sources are copied to build/nes_src/ with the cartridge's include files laid
# over the core's tracked ones (bounce_ball.nes, whose CHR ROM is empty and draws
# nothing); the tracked files stay as they are. XST
# reads ROM images by their bare names in its working directory, build/: the PRG
# image is copied there, and the CHR ROM is written there as nes_chr_rom_data.hex by
# scripts/chr_init_to_hex.py, which the core loads under XILINX_ISE instead of its
# assignment-style initial block (XST drops those contents).
#
#   make bit NES_ROM=/path/to/game.nes
#
# A PRG ROM larger than 32 KB goes in the ZBT SRAM instead (NES_EXT_PRG=1, the
# default for such a ROM): the core is built with NES_EXTERNAL_PRG, the console waits
# in reset after configuration, and `make load` writes the PRG ROM into the SRAM over
# JTAG, checks it and starts the console (scripts/nes_load_prg.py).
#
# The picture goes through two frame buffers (NES_FRAME_BUFFER, default on; set
# NES_FRAME_BUFFER=0 for the core's direct, tearing VGA output): the core's raster is
# locked to the NES frame and a 640x480 scanout shows the last finished frame.
#
# The CHR ROM is in block RAM: the core is built with NES_SYNC_CHR, which splits the
# pattern tables into two dual-port planes read synchronously (nes_chr_lo.hex and
# nes_chr_hi.hex, written by scripts/chr_init_to_hex.py), so a 128 KB CHR ROM takes
# 32 RAMB36.
NES_ROOT   := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
BOARD_ROOT := $(abspath $(NES_ROOT)/..)
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
BUILD_DIR  := $(NES_ROOT)/build

include $(BOARD_ROOT)/../../inc/tools.mk

SV2V    := $(SV2V_HOME)/bin/sv2v
ISE_BIN := $(XILINX_ISE_HOME)/bin/lin64
ISE_ENV := env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME)
PART    := xc5vlx50t-1-ff1136
OPENOCD := /NAS/tools/oss-cad-suite/bin/openocd
TOP     := ml505_nes_top

NES_HDL  := $(IADTM_ROOT)/iadtm_ip/units/consoles/nes/hdl
NES_ROM  ?= $(IADTM_ROOT)/iadtm_ip/units/consoles/nes/sw/out/hello_nes.nes
CART_DIR := $(BUILD_DIR)/cart
CART_GEN := $(IADTM_ROOT)/iadtm_ip/units/consoles/nes/sw/nes_tools/nes_ines_to_cart.py
CART_ROM := $(CART_DIR)/rom.txt
# PRG ROM in the SRAM when it is larger than 32 KB (iNES header byte 4 = 16 KB units).
NES_EXT_PRG ?= $(shell python3 -c "import sys; print(1 if open(sys.argv[1],'rb').read(16)[4] > 2 else 0)" $(NES_ROM))
EXT_DEFINE  := $(if $(filter 1,$(NES_EXT_PRG)),-D NES_EXTERNAL_PRG,) -D NES_SYNC_CHR \
               $(if $(filter 0,$(NES_FRAME_BUFFER)),,-D NES_FRAME_BUFFER)
UCF_ALL     := $(BUILD_DIR)/ml505_nes_all.ucf
SOURCES := \
	$(NES_ROOT)/hdl/ml505_nes_top.sv \
	$(wildcard $(NES_HDL)/*.sv) \
	$(wildcard $(IADTM_ROOT)/iadtm_ip/units/cpu/mos_6502/hdl/*.sv) \
	$(IADTM_ROOT)/iadtm_ip/units/math/hdl/math_common_pkg.sv \
	$(IADTM_ROOT)/iadtm_ip/units/math/fixed_point/hdl/fixed_point_add_subtract.sv \
	$(IADTM_ROOT)/iadtm_ip/units/math/fixed_point/hdl/fixed_point_shift_rotate.sv \
	$(wildcard $(IADTM_ROOT)/iadtm_ip/units/math/fixed_point/add/hdl/*.sv) \
	$(IADTM_ROOT)/iadtm_ip/units/math/fixed_point/shift_rotate/hdl/shift_rotate.sv \
	$(IADTM_ROOT)/iadtm_ip/units/peripheral/i2c/hdl/i2c_master.sv \
	$(BOARD_ROOT)/ip/ch7301c/hdl/ch7301c_init.sv \
	$(BOARD_ROOT)/ip/ch7301c/hdl/ch7301c_video_if.sv \
	$(NES_ROOT)/hdl/ml505_nes_prg_sram.sv \
	$(NES_ROOT)/hdl/ml505_nes_frame_buffer.sv \
	$(NES_ROOT)/hdl/ml505_nes_palette.sv \
	$(BOARD_ROOT)/hdl/ml505_jtag_debug.sv
CART_SVH := $(CART_DIR)/nes_cart_data.svh
NES_SRC  := $(BUILD_DIR)/nes_src

BUILD_V := $(BUILD_DIR)/ml505_nes.v
NGC     := $(BUILD_DIR)/ml505_nes.ngc
NGD     := $(BUILD_DIR)/ml505_nes.ngd
MAP_NCD := $(BUILD_DIR)/ml505_nes_map.ncd
PAR_NCD := $(BUILD_DIR)/ml505_nes.ncd
BIT     := $(BUILD_DIR)/ml505_nes.bit

.PHONY: all verilog synth bit program-hs2 load clean FORCE
all: bit
verilog: $(BUILD_V)
synth: $(NGC)
bit: $(BIT)

# rom.txt names the ROM the cartridge was made from; it changes (and the cartridge
# is remade) only when NES_ROM does.
$(CART_ROM): FORCE
	mkdir -p $(CART_DIR)
	echo "$(abspath $(NES_ROM))" | cmp -s - $@ || echo "$(abspath $(NES_ROM))" > $@

$(CART_SVH): $(CART_ROM) $(NES_ROM) $(CART_GEN)
	python3 $(CART_GEN) $(NES_ROM) --output $@ --manifest $(CART_DIR)/manifest.txt

$(BUILD_V): $(SOURCES) $(CART_SVH) $(wildcard $(NES_HDL)/*.sv $(NES_HDL)/*.svh) Makefile $(NES_ROOT)/scripts/chr_init_to_hex.py
	mkdir -p $(BUILD_DIR) $(NES_SRC)
	cp $(NES_HDL)/*.sv $(NES_HDL)/*.svh $(NES_SRC)/
	cp $(CART_DIR)/*.svh $(NES_SRC)/
	$(SV2V) -D SYNTHESIS -D XILINX_ISE $(EXT_DEFINE) -I $(NES_SRC) --top $(TOP) -w $@ \
		$(patsubst $(NES_HDL)/%,$(NES_SRC)/%,$(SOURCES))
	echo "$(NES_EXT_PRG)" > $(BUILD_DIR)/ext_prg.txt
	# XST 14.7 rejects automatic functions called on the right of a nonblocking
	# assignment (see ../Makefile); sv2v always emits them.
	sed -i 's/function automatic /function /g' $@
	cp $(CART_DIR)/nes_prg_data.hex $(BUILD_DIR)/
	python3 $(NES_ROOT)/scripts/chr_init_to_hex.py $(CART_DIR)/nes_chr_rom_init.svh \
		$(CART_SVH) $(BUILD_DIR)/nes_chr_rom_data.hex $(BUILD_DIR)/nes_chr_lo.hex $(BUILD_DIR)/nes_chr_hi.hex

$(NGC): $(BUILD_V) $(NES_ROOT)/ml505_nes.xst
	printf 'verilog work "ml505_nes.v"\n' > $(BUILD_DIR)/ml505_nes.prj
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/xst -ifn $(NES_ROOT)/ml505_nes.xst -ofn ml505_nes.syr

# One UCF: the base pins, and the SRAM's when the PRG ROM is external.
$(UCF_ALL): $(NES_ROOT)/ml505_nes.ucf $(NES_ROOT)/ml505_nes_sram.ucf $(BUILD_V)
	cat $(NES_ROOT)/ml505_nes.ucf $(if $(filter 1,$(NES_EXT_PRG)),$(NES_ROOT)/ml505_nes_sram.ucf,) > $@

$(NGD): $(NGC) $(UCF_ALL)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/ngdbuild -p $(PART) -uc $(UCF_ALL) ml505_nes.ngc ml505_nes.ngd

$(MAP_NCD): $(NGD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/map -w -pr b -p $(PART) -o ml505_nes_map.ncd ml505_nes.ngd ml505_nes.pcf

$(PAR_NCD): $(MAP_NCD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/par -w ml505_nes_map.ncd ml505_nes.ncd ml505_nes.pcf

$(BIT): $(PAR_NCD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o ml505_nes.twr ml505_nes.ncd ml505_nes.pcf
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/bitgen -w ml505_nes.ncd ml505_nes.bit

# Write the cartridge's PRG ROM into the SRAM, check it and start the console.
load:
	python3 $(NES_ROOT)/scripts/nes_load_prg.py $(CART_DIR)/nes_prg_data.hex

program-hs2: $(BIT)
	cd $(BOARD_ROOT) && $(OPENOCD) -f ml505_openocd.cfg \
		-c "init; pld load xc5v.pld $(BIT); shutdown"

clean:
	rm -rf $(BUILD_DIR)
