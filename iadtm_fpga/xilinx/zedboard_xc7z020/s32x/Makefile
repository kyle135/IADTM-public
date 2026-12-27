# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Sega 32X on the ZedBoard (Zynq-7000 XC7Z020; the PS only for its DDR), Vivado non-project
# flow.
#
#   make bit                     synthesis, place and route, bitstream (timing must be met)
#   make program [ROM=<path>]    ps7_init (the DDR), the cartridge into the DDR, the
#                                bitstream, ps7_post_config: xsdb over J17 ("PROG")
#   make read                    the running console over the same cable: frames, the SH-2s'
#                                program counters, errors (sw/s32x_read.tcl)
#   make sim [SIM_FRAMES=n]      Verilator: s32x_zed_core with modelled DDR ports and the
#                                demo cartridge; build/sim/frame.ppm is the last frame
#   make sim_check               sim, then from an SD card image, with BTNC, with the reset
#                                button, with no descriptor (targets of their own: -j5)
#   make sd_image [ROM=...]      build/sd/s32x_sd.img: the card for the PmodSD in JA
#   make cart [ROM=<path>]       the two DDR files only (build/cart/)
#
# The core is iadtm_ip/units/consoles/s32x. ROM is a raw cartridge image (.32x, .bin or .md,
# up to 4 MB; a Mega Drive cartridge runs too); without it the cartridge is the 32X unit's
# demo (needs sh-elf). ROMs are not stored here, and nothing in build/ is committed.
#----------------------------------------------------------------------------------------
SHELL          := /bin/bash
S32X_ZED       := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT     := $(abspath $(S32X_ZED)/../../../..)
IP_ROOT        := $(IADTM_ROOT)/iadtm_ip
ZED_ROOT       := $(abspath $(S32X_ZED)/..)
MD_ZED         := $(ZED_ROOT)/md
S32X_DIRECTORY := $(IP_ROOT)/units/consoles/s32x
BUILD_DIR      := $(S32X_ZED)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
XSDB       ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT   ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
PART       := xc7z020clg484-1
TOP        := s32x_zedboard_top
XDC        := $(S32X_ZED)/syn/s32x_zedboard.xdc
HW_SERVER  ?= localhost:3121
RUN_DIR    := $(BUILD_DIR)/$(TOP)
BIT        := $(RUN_DIR)/$(TOP).bit
DEFINES    := XILINX_VIVADO
SIM_FRAMES ?= 20

CART_BASE  := 0x10000000
DESC_BASE  := 0x10400000
SAVE_BASE  := 0x10700000
CART_DIR   := $(BUILD_DIR)/cart
DEMO_ROM   := $(S32X_DIRECTORY)/sw/out/s32x_demo.bin
ROM        ?= $(DEMO_ROM)

# The console's file lists (the Mega Drive's, the 32X's and the board's shared parts)
include $(S32X_DIRECTORY)/inc/s32x_filelist.mk
INCLUDES     := $(ALL_VERILOG_INCLUDE) $(S32X_DIRECTORY)/hdl
CORE_SOURCES := $(ALL_VERILOG_HDL_FILES) $(S32X_HDL) $(BOARD_HDL) $(S32X_ZED)/hdl/s32x_zed_core.sv
SOURCES      := $(CORE_SOURCES) $(ZED_ROOT)/ps1/hdl/ps1_zedboard_ps7.sv $(S32X_ZED)/hdl/s32x_zedboard_top.sv

.PHONY: cart sd_image bit program boot read sim sim_sd sim_save sim_btnc sim_button sim_nodesc sim_check clean FORCE

$(DEMO_ROM): $(addprefix $(S32X_DIRECTORY)/sw/, s32x_demo.s s32x_demo_sh2.c s32x_demo_crt0.S s32x_demo_sh2.ld)
	$(MAKE) -C $(S32X_DIRECTORY) demo

# The two files in the DDR: the Mega Drive's, with its tool. ROM stays out of make's
# prerequisites (except the demo, which make builds), so its path may contain spaces.
cart: $(filter $(DEMO_ROM),$(ROM)) FORCE
	mkdir -p $(CART_DIR)
	python3 $(MD_ZED)/sw/md_cart_image.py "$(ROM)" $(CART_DIR)/rom.bin $(CART_DIR)/desc.bin

# The SD card image (tag 32X): write it raw to a card for the PmodSD in JA. With a save in
# the ROM's header (battery RAM, NBA Jam TE's EEPROM) a blank save file goes third, at
# SAVE_BASE: the board loads it into md_cart and writes it back to the card when the game
# changes it (zedboard_sd_save.sv). SAVE=<file> gives the save file instead.
SD_IMG    := $(BUILD_DIR)/sd/s32x_sd.img
SAVE      ?=
SAVE_FILE  = $(dir $(SD_IMG))save.bin
sd_image: cart
	mkdir -p $(dir $(SD_IMG))
	$(if $(SAVE),cp "$(SAVE)" $(SAVE_FILE),python3 $(MD_ZED)/sw/md_save_file.py "$(ROM)" $(SAVE_FILE))
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(SD_IMG) 32X \
		$(CART_DIR)/rom.bin@$(CART_BASE) $(CART_DIR)/desc.bin@$(DESC_BASE) \
		$$([ -s $(SAVE_FILE) ] && echo $(SAVE_FILE)@$(SAVE_BASE))

bit:
	mkdir -p $(RUN_DIR)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(BUILD_DIR)/includes.f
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

read:
	$(XSDB) $(S32X_ZED)/sw/s32x_read.tcl $(HW_SERVER)

# s32x_zed_core with the modelled DDR ports (no MMCM, PS7 or ODDR)
SIM_DIR := $(BUILD_DIR)/sim
SIM_BIN := $(SIM_DIR)/obj_dir/Vs32x_zed_core_tb
SIM_HVL := $(ZED_ROOT)/snes/hvl/axi3_ddr_model.sv $(ZED_ROOT)/hvl/zedboard_sd_card_model.sv \
	$(ZED_ROOT)/hvl/zedboard_axi_write_model.sv $(IP_ROOT)/units/consoles/ss/hvl/ss_axi_ddr_model.sv \
	$(S32X_ZED)/hvl/s32x_zed_core_tb.sv
SIM     := cd $(SIM_DIR) && ./obj_dir/Vs32x_zed_core_tb
CART    := +ROM=$(CART_DIR)/rom.bin +DESC=$(CART_DIR)/desc.bin
$(SIM_BIN): $(CORE_SOURCES) $(SIM_HVL)
	mkdir -p $(SIM_DIR)
	$(VERILATOR) -sv --timing --binary -O3 -j $(VERILATOR_BUILD_JOBS) \
		-CFLAGS "-O2 -march=native" -MAKEFLAGS "OPT_FAST=-O2" \
		-Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		--top-module s32x_zed_core_tb $(addprefix -I,$(INCLUDES)) \
		--Mdir $(SIM_DIR)/obj_dir $(SIM_HVL) $(CORE_SOURCES) > $(SIM_DIR)/build.log 2>&1 \
		|| { grep -m10 -E '%Error|error:' $(SIM_DIR)/build.log; exit 1; }

sim: cart $(SIM_BIN)
	$(SIM) $(CART) +frames=$(SIM_FRAMES) +ppm=frame.ppm
sim_sd: sd_image $(SIM_BIN)
	$(SIM) +SD=$(SD_IMG) +ROM=$(CART_DIR)/rom.bin +frames=$(SIM_FRAMES)
# The save on the card: the demo with a 1,500-byte save file of random bytes
SAVE_DIR := $(BUILD_DIR)/save
sim_save: cart $(SIM_BIN)
	mkdir -p $(SAVE_DIR)
	head -c 1500 /dev/urandom > $(SAVE_DIR)/random.bin
	$(MAKE) sd_image SAVE=$(SAVE_DIR)/random.bin SD_IMG=$(SAVE_DIR)/s32x_save.img
	$(SIM) +SD=$(SAVE_DIR)/s32x_save.img +SAVE=$(SAVE_DIR)/random.bin +frames=$(SIM_FRAMES)
sim_btnc: cart $(SIM_BIN)
	$(SIM) $(CART) +frames=$(SIM_FRAMES) +btnc=10
sim_button: cart $(SIM_BIN)
	$(SIM) $(CART) +frames=$(SIM_FRAMES) +button=12
sim_nodesc: cart $(SIM_BIN)
	$(SIM) +ROM=$(CART_DIR)/rom.bin +nodesc
sim_check: sim sim_sd sim_save sim_btnc sim_button sim_nodesc

clean:
	rm -rf $(BUILD_DIR)
