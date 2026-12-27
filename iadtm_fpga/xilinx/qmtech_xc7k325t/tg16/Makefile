# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# The TurboDuo and the SuperGrafx on the QMTECH XC7K325T board: card images and benches. The
# bitstreams are the board's: make -C .. bit IMAGE=tg16 or IMAGE=sgx (program likewise).
#
#   make sd_image TG16_ROM=<path> [DISC=<game.img>]
#                               build/sd/tg16_duo_sd.img: a card with a HuCard of up to 1 MB
#                               (.pce), or with the System Card and a disc after it (the
#                               image from iadtm_ip's tg16_cd_image.py)
#   make sd_image SGX=1 TG16_ROM=<path>
#                               build/sd/tg16_sgx_sd.img, a SuperGrafx one
#   make load TG16_ROM=<path>   the HuCard over JTAG into the running image's DDR3 (taken for
#                               the System Card; the disc from the card)
#   make remote ARGS="status"   press the pad and read the disc's status over JTAG (sw/tg16_remote.tcl)
#   make check                  cart_check, sd_check and duo_sd_check (Verilator); the whole
#                               image with the DDR3 controller is make -C .. tg16_check
#   make duo_sys_check SYS_ROM=<syscard.pce> SYS_DISC=<game.img> [SYS_FRAMES=n] [SYS_ARGS=...] [SGX=1]
#                               the whole TurboDuo board against modelled DDR and
#                               SD card (frames in build/duo_sys/)
#
# The console is iadtm_ip/units/consoles/tg16 (and the HuC6280 CPU unit). The HuCard build,
# with the card in block RAM, is ../../zedboard_xc7z020/tg16. Images are written to build/
# (never committed).
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
TG16_ROOT  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(TG16_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BOARD_ROOT := $(abspath $(TG16_ROOT)/..)
ZED_ROOT   := $(abspath $(BOARD_ROOT)/../zedboard_xc7z020)
BUILD_DIR  := $(TG16_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := check

XILINX_VIVADO_VERSIONS ?= 2026.1
VIVADO    := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
HW_SERVER ?= localhost:3121
SGX       ?=
TG16_ROM  ?=
DISC      ?=
CART_BASE := 0x10000000

# The image's sources without the top and what only the top has
BOARD_SOURCES := $(shell $(MAKE) -s --no-print-directory -C $(BOARD_ROOT) print_sources IMAGE=tg16)
SOURCES := $(filter-out $(BOARD_ROOT)/hdl/% %/tg16_qk7_top.sv %/tmds_encoder.sv %/dvi_serializer.sv \
	%/i2c_master.sv %/adau1761_out.sv %/usbh_phy.sv %/usbh_xact.sv %/usbh_hid_host.sv %/zedboard_usb_pad.sv,$(BOARD_SOURCES))

.PHONY: sd_image load remote clean cart_check sd_check duo_sd_check check duo_sys_check

# Tags TG16DUO and TG16SGX: the HuCard over its 1 MB of the DDR, the type block at + 1.25 MB
# (tg16_duo_board) and, after the System Card, the disc DISC
SD_IMG := $(BUILD_DIR)/sd/$(if $(filter 1,$(SGX)),tg16_sgx_sd.img,tg16_duo_sd.img)
sd_image:
	@test -n "$(TG16_ROM)" || { echo "usage: make sd_image [SGX=1] TG16_ROM=<.pce> [DISC=<game.img>]"; exit 2; }
	mkdir -p $(BUILD_DIR)/sd
	python3 $(TG16_ROOT)/sw/tg16_cart_image.py "$(TG16_ROM)" $(BUILD_DIR)/sd/cart.bin $(BUILD_DIR)/sd/type.bin
	@test -z "$(DISC)" || { test "$(SGX)" != 1 && cmp -s -n 1 $(BUILD_DIR)/sd/type.bin <(printf '\001'); } \
		|| { echo "DISC needs the System Card as TG16_ROM, and not SGX=1"; exit 2; }
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(SD_IMG) $(if $(filter 1,$(SGX)),TG16SGX,TG16DUO) \
		$(BUILD_DIR)/sd/cart.bin@$(CART_BASE) $(BUILD_DIR)/sd/type.bin@0x10140000 $(if $(DISC),--after "$(DISC)")

# The board's address bits 31 to 28 are dropped: 1000_0000h is 0. Bit 8 of the GPIO holds the reset
load:
	@test -n "$(TG16_ROM)" || { echo "usage: make load TG16_ROM=<System Card .pce> (IMAGE=sgx: a SuperGrafx HuCard)"; exit 2; }
	mkdir -p $(BUILD_DIR)
	python3 $(TG16_ROOT)/sw/tg16_cart_image.py "$(TG16_ROM)" $(BUILD_DIR)/tg16_cart.bin
	$(MAKE) --no-print-directory -C $(BOARD_ROOT) gpio VALUE=0x100
	$(MAKE) --no-print-directory -C $(BOARD_ROOT) load FILES="$(BUILD_DIR)/tg16_cart.bin@0"
	$(MAKE) --no-print-directory -C $(BOARD_ROOT) gpio VALUE=0

ARGS ?= status
remote:
	mkdir -p $(BUILD_DIR)
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_remote.log -source $(TG16_ROOT)/sw/tg16_remote.tcl -tclargs $(HW_SERVER) $(ARGS)

# Benches (Verilator; VERILATOR_HOME from tools.mk)
VERILATOR_BENCH := $(VERILATOR) --binary --sv --timing -O2 -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS)
CART_SIM := $(BUILD_DIR)/cart_sim
SD_SIM   := $(BUILD_DIR)/sd_sim
DUO_SIM  := $(BUILD_DIR)/duo_sys
# The cartridge's cache against a modelled HP port, driven as the HuC6280 drives the bus
cart_check:
	mkdir -p $(CART_SIM)
	$(VERILATOR_BENCH) --top-module tg16_ddr_cart_tb --Mdir $(CART_SIM) -o sim \
		$(TG16_ROOT)/hdl/tg16_ddr_cart.sv $(TG16_ROOT)/hvl/tg16_axi3_ddr_model.sv $(TG16_ROOT)/hvl/tg16_ddr_cart_tb.sv
	$(CART_SIM)/sim
# The SD disc against modelled cards (SDHC, v1, a failing block, none)
sd_check:
	mkdir -p $(SD_SIM)
	$(VERILATOR_BENCH) --top-module tg16_sd_disc_tb --Mdir $(SD_SIM) -o sim \
		$(TG16_ROOT)/hdl/tg16_sd_disc.sv $(TG16_ROOT)/hvl/tg16_sd_card_model.sv $(TG16_ROOT)/hvl/tg16_sd_disc_tb.sv
	$(SD_SIM)/sim
check: cart_check sd_check duo_sd_check
# The SD card's images through the whole board (tg16_duo_sd_tb): a 1 MB HuCard that reads all its
# banks, the same card typed as a System Card, a disc alone, a System Card and disc on one card,
# another build's card, no card, resets during and after the load, and the SuperGrafx build
DSD := $(BUILD_DIR)/duo_sd
duo_sd_check:
	mkdir -p $(DSD)
	$(MAKE) --no-print-directory $(DSD)/sim_duo $(DSD)/sim_sgx
	bash $(TG16_ROOT)/sw/tg16_duo_sd_check.sh $(DSD) $(TG16_ROOT)/sw $(ZED_ROOT)/sw
$(DSD)/sim_duo $(DSD)/sim_sgx: $(DSD)/sim_%: $(SOURCES) $(wildcard $(TG16_ROOT)/hvl/*.sv)
	mkdir -p $(DSD)
	$(VERILATOR_BENCH) -O3 --top-module tg16_duo_sd_tb --Mdir $(DSD)/obj_$* -o $@ $(if $(filter sgx,$*),-GSGX=1) \
		$(SOURCES) \
		$(TG16_ROOT)/hvl/tg16_axi3_ddr_model.sv $(TG16_ROOT)/hvl/tg16_sd_card_model.sv \
		$(TG16_ROOT)/hvl/tg16_duo_sd_tb.sv > $(DSD)/build_$*.log 2>&1 || { grep -m10 %Error $(DSD)/build_$*.log; exit 1; }
# The whole TurboDuo board: the System Card from a modelled DDR, a disc from a modelled card
SYS_ROM    ?=
SYS_DISC   ?=
SYS_FRAMES ?= 600
SYS_FRAME_AT ?= $(SYS_FRAMES)
SYS_ARGS   ?=
duo_sys_check:
	@test -n "$(SYS_ROM)" || { echo "usage: make duo_sys_check SYS_ROM=<syscard.pce> [SYS_DISC=<game.img or a sd_image>] [SYS_FRAMES=n] [SYS_ARGS=...]"; exit 2; }
	mkdir -p $(DUO_SIM)
	python3 $(TG16_ROOT)/sw/tg16_cart_image.py $(SYS_ROM) $(DUO_SIM)/cart.bin
	$(VERILATOR_BENCH) --top-module tg16_duo_sys_tb --Mdir $(DUO_SIM) -o sim $(if $(filter 1,$(SGX)),-GCD_ENA=0 -GSGX_ENA=1) \
		$(SOURCES) \
		$(TG16_ROOT)/hvl/tg16_axi3_ddr_model.sv $(TG16_ROOT)/hvl/tg16_sd_card_model.sv \
		$(TG16_ROOT)/hvl/tg16_duo_sys_tb.sv
	cd $(DUO_SIM) && ./sim +DDR_LOAD=$(DUO_SIM)/cart.bin $(if $(SYS_DISC),+SD_IMAGE=$(abspath $(SYS_DISC))) \
		+FRAMES=$(SYS_FRAMES) +FRAME_OUT=$(DUO_SIM)/frame +FRAME_AT=$(SYS_FRAME_AT) $(SYS_ARGS)

clean:
	rm -rf $(BUILD_DIR)
