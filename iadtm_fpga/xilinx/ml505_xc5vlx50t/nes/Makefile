# ML505 (XC5VLX50T): the NES console (iadtm_ip/units/consoles/nes) as its own image.
#
#   make bit           sv2v, XST, NGDBuild, MAP, PAR, TRCE and BitGen into build/
#   make program-hs2   load build/ml505_nes.bit through a Digilent JTAG-HS2
#
# The cartridge is NES_ROM (an iNES file, mappers 0/1/2/3/4/7; default the repo's
# hello_nes.nes). The core's nes_ines_to_cart.py converts it into build/cart/, which
# goes ahead of the core's hdl/ on the include path, so the core's tracked ROM files
# (bounce_ball.nes, whose CHR ROM is empty and draws nothing) stay as they are. XST
# reads ROM images by their bare names in its working directory, build/: the PRG
# image is copied there, and the CHR ROM is written there as nes_chr_rom_data.hex by
# scripts/chr_init_to_hex.py, which the core loads under XILINX_ISE instead of its
# assignment-style initial block (XST drops those contents).
#
#   make bit NES_ROM=/path/to/game.nes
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
	$(BOARD_ROOT)/ip/ch7301c/hdl/ch7301c_video_if.sv
CART_SVH := $(CART_DIR)/nes_cart_data.svh

BUILD_V := $(BUILD_DIR)/ml505_nes.v
NGC     := $(BUILD_DIR)/ml505_nes.ngc
NGD     := $(BUILD_DIR)/ml505_nes.ngd
MAP_NCD := $(BUILD_DIR)/ml505_nes_map.ncd
PAR_NCD := $(BUILD_DIR)/ml505_nes.ncd
BIT     := $(BUILD_DIR)/ml505_nes.bit

.PHONY: all verilog synth bit program-hs2 clean FORCE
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

$(BUILD_V): $(SOURCES) $(CART_SVH) Makefile $(NES_ROOT)/scripts/chr_init_to_hex.py
	mkdir -p $(BUILD_DIR)
	$(SV2V) -D SYNTHESIS -D XILINX_ISE -I $(CART_DIR) -I $(NES_HDL) --top $(TOP) -w $@ $(SOURCES)
	# XST 14.7 rejects automatic functions called on the right of a nonblocking
	# assignment (see ../Makefile); sv2v always emits them.
	sed -i 's/function automatic /function /g' $@
	cp $(CART_DIR)/nes_prg_data.hex $(BUILD_DIR)/
	python3 $(NES_ROOT)/scripts/chr_init_to_hex.py $(CART_DIR)/nes_chr_rom_init.svh \
		$(CART_SVH) $(BUILD_DIR)/nes_chr_rom_data.hex

$(NGC): $(BUILD_V) $(NES_ROOT)/ml505_nes.xst
	printf 'verilog work "ml505_nes.v"\n' > $(BUILD_DIR)/ml505_nes.prj
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/xst -ifn $(NES_ROOT)/ml505_nes.xst -ofn ml505_nes.syr

$(NGD): $(NGC) $(NES_ROOT)/ml505_nes.ucf
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/ngdbuild -p $(PART) -uc $(NES_ROOT)/ml505_nes.ucf ml505_nes.ngc ml505_nes.ngd

$(MAP_NCD): $(NGD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/map -w -pr b -p $(PART) -o ml505_nes_map.ncd ml505_nes.ngd ml505_nes.pcf

$(PAR_NCD): $(MAP_NCD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/par -w ml505_nes_map.ncd ml505_nes.ncd ml505_nes.pcf

$(BIT): $(PAR_NCD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o ml505_nes.twr ml505_nes.ncd ml505_nes.pcf
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/bitgen -w ml505_nes.ncd ml505_nes.bit

program-hs2: $(BIT)
	cd $(BOARD_ROOT) && $(OPENOCD) -f ml505_openocd.cfg \
		-c "init; pld load xc5v.pld $(BIT); shutdown"

clean:
	rm -rf $(BUILD_DIR)
