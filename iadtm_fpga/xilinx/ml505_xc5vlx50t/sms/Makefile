# ML505 (XC5VLX50T): the Sega Master System console (iadtm_ip/units/consoles/sms) as
# its own image.
#
#   make bit                         sv2v, XST, NGDBuild, MAP, PAR, TRCE and BitGen into build/
#   make program-hs2                 load build/ml505_sms.bit through a Digilent JTAG-HS2
#   make load SMS_ROM=/path/game.sms write the cartridge ROM into the SRAM, check it, run
#
# The bitstream does not depend on the cartridge: the core is built with
# SMS_EXTERNAL_ROM and reads its ROM from the ZBT SRAM (one byte per word, 256 KB,
# through ../nes/hdl/ml505_nes_prg_sram.sv). After configuration the console waits
# in reset; `make load` converts SMS_ROM (scripts/sms_rom_to_sram_hex.py), writes it
# over JTAG with the NES image's loader (../nes/scripts/nes_load_prg.py, signature
# 0x53), reads it back and starts the console. SMS_ROM defaults to the core's
# ball_bounce.c built with VBLANK_SYNC=1 (build/ball_bounce_vsync.sms): a 16x8 ball
# that moves one pixel per frame. (The core's ball_bounce_sprite.sms moves every
# main-loop pass, for short simulation captures, and is far too fast to watch.)
SMS_ROOT   := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
BOARD_ROOT := $(abspath $(SMS_ROOT)/..)
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
BUILD_DIR  := $(SMS_ROOT)/build

include $(BOARD_ROOT)/../../inc/tools.mk
# tools.mk's first target is ip_clean_global; a bare `make` builds instead
.DEFAULT_GOAL := all

SV2V    := $(SV2V_HOME)/bin/sv2v
ISE_BIN := $(XILINX_ISE_HOME)/bin/lin64
ISE_ENV := env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME)
PART    := xc5vlx50t-1-ff1136
OPENOCD := /NAS/tools/oss-cad-suite/bin/openocd
TOP     := ml505_sms_top

SMS_CORE := $(IADTM_ROOT)/iadtm_ip/units/consoles/sms
BALL_ROM := $(BUILD_DIR)/ball_bounce_vsync.sms
SMS_ROM  ?= $(BALL_ROM)
ROM_HEX  := $(BUILD_DIR)/sms_rom_sram.hex

# The core's file list (ALL_VERILOG_HDL_FILES, ALL_VERILOG_INCLUDE), without the
# shared true_dual_port_memory, which XST cannot read: under XILINX_ISE the core's
# memories (sms_wram, sms_vram, sms_ram_dp) use block RAM primitives or inferred RAM.
include $(SMS_CORE)/inc/sms_filelist.mk

SOURCES := \
	$(SMS_ROOT)/hdl/ml505_sms_top.sv \
	$(filter-out %/true_dual_port_memory.sv,$(ALL_VERILOG_HDL_FILES)) \
	$(IADTM_ROOT)/iadtm_ip/units/peripheral/i2c/hdl/i2c_master.sv \
	$(BOARD_ROOT)/ip/ch7301c/hdl/ch7301c_init.sv \
	$(BOARD_ROOT)/ip/ch7301c/hdl/ch7301c_video_if.sv \
	$(BOARD_ROOT)/nes/hdl/ml505_nes_prg_sram.sv \
	$(BOARD_ROOT)/hdl/ml505_jtag_debug.sv
DEFINES := -D SYNTHESIS -D XILINX_ISE -D SMS_EXTERNAL_ROM -D SMS_EXTERNAL_PAD -D SMS_FULL_RENDER

BUILD_V := $(BUILD_DIR)/ml505_sms.v
NGC     := $(BUILD_DIR)/ml505_sms.ngc
NGD     := $(BUILD_DIR)/ml505_sms.ngd
MAP_NCD := $(BUILD_DIR)/ml505_sms_map.ncd
PAR_NCD := $(BUILD_DIR)/ml505_sms.ncd
BIT     := $(BUILD_DIR)/ml505_sms.bit

.PHONY: all verilog synth bit program-hs2 rom load verify clean
all: bit
verilog: $(BUILD_V)
synth: $(NGC)
bit: $(BIT)

$(BUILD_V): $(SOURCES) Makefile
	mkdir -p $(BUILD_DIR)
	$(SV2V) $(DEFINES) $(addprefix -I ,$(ALL_VERILOG_INCLUDE)) --top $(TOP) -w $@ $(SOURCES)
	# XST 14.7 rejects automatic functions called on the right of a nonblocking
	# assignment (see ../Makefile); sv2v always emits them.
	sed -i 's/function automatic /function /g' $@

$(NGC): $(BUILD_V) $(SMS_ROOT)/ml505_sms.xst
	printf 'verilog work "ml505_sms.v"\n' > $(BUILD_DIR)/ml505_sms.prj
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/xst -ifn $(SMS_ROOT)/ml505_sms.xst -ofn ml505_sms.syr

$(NGD): $(NGC) $(SMS_ROOT)/ml505_sms.ucf
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/ngdbuild -p $(PART) -uc $(SMS_ROOT)/ml505_sms.ucf ml505_sms.ngc ml505_sms.ngd

$(MAP_NCD): $(NGD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/map -w -pr b -p $(PART) -o ml505_sms_map.ncd ml505_sms.ngd ml505_sms.pcf

$(PAR_NCD): $(MAP_NCD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/par -w ml505_sms_map.ncd ml505_sms.ncd ml505_sms.pcf

$(BIT): $(PAR_NCD)
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/trce -v 10 -o ml505_sms.twr ml505_sms.ncd ml505_sms.pcf
	cd $(BUILD_DIR) && $(ISE_ENV) $(ISE_BIN)/bitgen -w ml505_sms.ncd ml505_sms.bit

# The default cartridge: the core's ball test, waiting for vblank each frame (SDCC from
# tools.mk's SDCC_HOME)
rom: $(BALL_ROM)
$(BALL_ROM): $(SMS_CORE)/sw/ball_bounce.c
	mkdir -p $(BUILD_DIR)
	cd $(BUILD_DIR) && sdcc -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000 \
		-DBALL_MODE=BALL_MODE_SPRITE -DVBLANK_SYNC=1 -o ball_bounce_vsync.ihx $<
	objcopy -Iihex -Obinary $(BUILD_DIR)/ball_bounce_vsync.ihx $@

# The SRAM image is remade on every load, so SMS_ROM= always takes effect.
load: $(filter $(BALL_ROM),$(SMS_ROM))
	mkdir -p $(BUILD_DIR)
	python3 $(SMS_ROOT)/scripts/sms_rom_to_sram_hex.py "$(SMS_ROM)" $(ROM_HEX)
	python3 $(BOARD_ROOT)/nes/scripts/nes_load_prg.py $(ROM_HEX) --sig 0x53

verify:
	python3 $(BOARD_ROOT)/nes/scripts/nes_load_prg.py $(ROM_HEX) --sig 0x53 --verify-only

program-hs2: $(BIT)
	cd $(BOARD_ROOT) && $(OPENOCD) -f ml505_openocd.cfg \
		-c "init; pld load xc5v.pld $(BIT); shutdown"

clean:
	rm -rf $(BUILD_DIR)
