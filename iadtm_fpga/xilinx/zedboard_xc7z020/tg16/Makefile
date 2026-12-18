# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# TurboGrafx-16 on the ZedBoard (Zynq-7000 XC7Z020, PL only), Vivado non-project flow.
#
#   make bit                    the 8 KB test card, then synthesis, place and route, bitstream
#   make bit TG16_ROM=<path>    the same with a HuCard image (.pce) of up to 384 KB built in
#   make program                load it over the J17 ("PROG") USB-JTAG port
#
# The TurboDuo (FEAT-049): the HuCard (the Super System Card 3.0), Super RAM and CD RAM in the
# PS DDR, the disc on a PmodSD in JA (the image from iadtm_ip's tg16_cd_image.py, raw from
# block 0), the codec at 44.1 kHz:
#   make bit DUO=1                          synthesis, place and route, bitstream
#   make program DUO=1 TG16_ROM=<path>      ps7_init, the ROM (.pce, up to 1 MB) into the DDR,
#                                           the bitstream, ps7_post_config (xsdb, J17)
#   make check                              cart_check and sd_check (Verilator)
#   make duo_sys_check SYS_ROM=<syscard.pce> SYS_DISC=<game.img> [SYS_FRAMES=n] [SYS_ARGS=...]
#                                           the whole TurboDuo board against modelled DDR and
#                                           SD card (frames in build/duo_sys/)
#
# The SuperGrafx (FEAT-050): the TurboDuo build without its CD unit (no Super RAM, no SD
# card), with a second VDC and the HuC6202; the HuCard (up to 1 MB) in the PS DDR. SW4 up
# at reset is the console's switch at PC Engine, down at SuperGrafx:
#   make bit SGX=1
#   make program SGX=1 TG16_ROM=<path>      as for the TurboDuo, with a SuperGrafx HuCard
#   make duo_sys_check SGX=1 SYS_ROM=<card.pce> [SYS_FRAMES=n]   the board in simulation
#
# The console is iadtm_ip/units/consoles/tg16 (and the HuC6280 CPU unit). The ROM image is
# written to build/ (never committed). Vivado runs in build/.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
TG16_ROOT  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(TG16_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BUILD_DIR  := $(TG16_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO    := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
PART      := xc7z020clg484-1
DUO       ?=
SGX       ?=
ifeq ($(SGX),1)
DUO       := 1
DEFINES   += TG16_SGX
endif
ifeq ($(DUO),1)
TOP       := tg16_duo_zedboard_top
XDC       := $(TG16_ROOT)/syn/tg16_duo_zedboard.xdc
else
TOP       := tg16_zedboard_top
XDC       := $(TG16_ROOT)/syn/tg16_zedboard.xdc
endif
DEFINES   ?=
HW_SERVER ?= localhost:3121
TG16_ROM  ?=
XSDB      ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT  ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
ZED_ROOT  := $(abspath $(TG16_ROOT)/..)
CART_BASE := 0x10000000

CPU := $(IP_ROOT)/units/cpu/huc_6280/hdl
MEM := $(IP_ROOT)/units/memory
TGH := $(IP_ROOT)/units/consoles/tg16/hdl
SOURCES := \
	$(addprefix $(CPU)/, huc_6280_regs.sv huc_6280_inst.sv huc_6280_core.sv huc_6280_mmu.sv \
		huc_6280_timer.sv huc_6280_psg.sv huc_6280_gpio.sv huc6280.sv) \
	$(MEM)/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
	$(MEM)/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(addprefix $(TGH)/, tg16_controller_port.sv tg16_cd_drive.sv tg16_cd_adpcm.sv tg16_cd.sv tg16_vdc_render.sv tg16_vdc.sv tg16_vce.sv tg16_arcade.sv tg16_vpc.sv \
		tg16_system.sv tg16.sv) \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(ZED_ROOT)/hdl/zedboard_volume.sv
# The TurboDuo board (also the system bench's), then the top
DUO_BOARD := $(addprefix $(TG16_ROOT)/hdl/, tg16_ddr_cart.sv tg16_sd_disc.sv tg16_duo_board.sv)
# The USB pad (an SNES-style USB controller on the PMOD-USBHOST in JC)
USBH    := $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost
USB_PAD := $(addprefix $(USBH)/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) $(ZED_ROOT)/hdl/zedboard_usb_pad.sv
ifeq ($(DUO),1)
SOURCES += $(DUO_BOARD) $(USB_PAD) $(ZED_ROOT)/hdl/zedboard_ps7_hp0.sv $(ZED_ROOT)/hdl/zedboard_oled_text.sv $(TG16_ROOT)/hdl/tg16_duo_zedboard_top.sv
else
SOURCES += $(USB_PAD) $(ZED_ROOT)/hdl/zedboard_sd_loader.sv $(TG16_ROOT)/hdl/tg16_zedboard_top.sv
endif
INCLUDES := $(BUILD_DIR)

BIT := $(BUILD_DIR)/$(TOP)/$(TOP).bit

.PHONY: rom sd_image bit program clean cart_check sd_check oled_check usb_pad_check check duo_sys_check hucard_sd_check

rom:
	python3 $(TG16_ROOT)/sw/tg16_rom_image.py $(BUILD_DIR) $(if $(DUO),,$(if $(TG16_ROM),"$(TG16_ROM)"))

# The HuCard build's SD card image (tag TG16): TG16_ROM (or the test card) laid out as
# 384 KB, for the PmodSD in JA
SD_IMG := $(BUILD_DIR)/sd/tg16_sd.img
sd_image:
	mkdir -p $(BUILD_DIR)/sd
	python3 $(TG16_ROOT)/sw/tg16_rom_image.py $(BUILD_DIR)/sd $(if $(TG16_ROM),"$(TG16_ROM)")
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(SD_IMG) TG16 $(BUILD_DIR)/sd/tg16_rom.bin@0

# The HuCard top in Verilator with a card holding a random 384 KB HuCard (every byte must
# reach the core's write port while it is held in reset), then with no card
HSD := $(BUILD_DIR)/hucard_sd
hucard_sd_check: rom
	mkdir -p $(HSD)
	$(VERILATOR) --binary --timing -sv -O2 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
		--top-module tg16_hucard_sd_tb -I$(BUILD_DIR) $(addprefix -I,$(TG16_INC)) --Mdir $(HSD)/obj_dir -o sim \
		$(ZED_ROOT)/hvl/zedboard_sd_card_model.sv $(TG16_ROOT)/hvl/tg16_hucard_sd_tb.sv $(SOURCES) \
		> $(HSD)/build.log 2>&1 || { grep -m10 %Error $(HSD)/build.log; exit 1; }
	head -c 393216 /dev/urandom > $(HSD)/rnd.bin
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(HSD)/rnd.img TG16 $(HSD)/rnd.bin@0
	cd $(HSD) && ./obj_dir/sim +SD=rnd.img +ROM=rnd.bin
	cd $(HSD) && ./obj_dir/sim

bit: rom
	mkdir -p $(BUILD_DIR)/$(TOP)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(BUILD_DIR)/includes.f
	cd $(BUILD_DIR)/$(TOP) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) XILINX_VIVADO $(DEFINES)

ifeq ($(DUO),1)
# ps7_init first (the cartridge bus is in the PS DDR), the ROM, the bitstream, ps7_post_config
program:
	@test -n "$(TG16_ROM)" || { echo "usage: make program DUO=1 TG16_ROM=<Super System Card .pce> (SGX=1: a SuperGrafx HuCard)"; exit 2; }
	python3 $(TG16_ROOT)/sw/tg16_cart_image.py "$(TG16_ROM)" $(BUILD_DIR)/tg16_cart.bin
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(BUILD_DIR)/tg16_cart.bin@$(CART_BASE)
else
program:
	cd $(BUILD_DIR)/$(TOP) && $(VIVADO) -source $(IP_ROOT)/tools/run_xilinx_program.tcl \
		-tclargs $(BIT) $(PART) $(HW_SERVER)
endif

# Benches (Verilator; VERILATOR_HOME from tools.mk)
VERILATOR_BENCH := $(VERILATOR) --binary --sv --timing -O2 -Wno-fatal -Wno-TIMESCALEMOD -j 8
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
OLED_SIM := $(BUILD_DIR)/oled_sim
oled_check:
	mkdir -p $(OLED_SIM)
	$(VERILATOR_BENCH) --top-module zedboard_oled_text_tb --Mdir $(OLED_SIM) -o sim \
		$(ZED_ROOT)/hdl/zedboard_oled_text.sv $(TG16_ROOT)/hvl/zedboard_oled_text_tb.sv
	$(OLED_SIM)/sim
# The USB pad against the modelled USB device (Vivado's xsim: the bench drives bus strengths)
USB_SIM  := $(BUILD_DIR)/usb_sim
XSIM_BIN := $(XILINX_VIVADO_HOME)/bin
usb_pad_check:
	mkdir -p $(USB_SIM)
	cd $(USB_SIM) && $(XSIM_BIN)/xvlog -sv $(USB_PAD) $(USBH)/hvl/usb_hid_dev_model.sv \
		$(ZED_ROOT)/hvl/zedboard_usb_pad_tb.sv && \
		$(XSIM_BIN)/xelab -timescale 1ns/1ps zedboard_usb_pad_tb -s usb_pad && \
		$(XSIM_BIN)/xsim usb_pad -R | tee usb_pad.log && grep -q "SIMULATION PASS" usb_pad.log
check: cart_check sd_check oled_check usb_pad_check
# The whole TurboDuo board: the System Card from a modelled DDR, a disc from a modelled card
SYS_ROM    ?=
SYS_DISC   ?=
SYS_FRAMES ?= 600
SYS_FRAME_AT ?= $(SYS_FRAMES)
SYS_ARGS   ?=
DUO_SYS_SOURCES := $(filter-out %/i2c_master.sv %/adau1761_out.sv $(USB_PAD),$(SOURCES)) $(DUO_BOARD)
duo_sys_check:
	@test -n "$(SYS_ROM)" || { echo "usage: make duo_sys_check SYS_ROM=<syscard.pce> [SYS_DISC=<game.img>] [SYS_FRAMES=n] [SYS_ARGS=...]"; exit 2; }
	mkdir -p $(DUO_SIM)
	python3 $(TG16_ROOT)/sw/tg16_cart_image.py $(SYS_ROM) $(DUO_SIM)/cart.bin
	$(VERILATOR_BENCH) --top-module tg16_duo_sys_tb --Mdir $(DUO_SIM) -o sim $(if $(filter 1,$(SGX)),-GCD_ENA=0 -GSGX_ENA=1) \
		$(sort $(filter-out %_zedboard_top.sv %/zedboard_ps7_hp0.sv,$(DUO_SYS_SOURCES))) \
		$(TG16_ROOT)/hvl/tg16_axi3_ddr_model.sv $(TG16_ROOT)/hvl/tg16_sd_card_model.sv \
		$(TG16_ROOT)/hvl/tg16_duo_sys_tb.sv
	cd $(DUO_SIM) && ./sim +DDR_LOAD=$(DUO_SIM)/cart.bin $(if $(SYS_DISC),+SD_IMAGE=$(abspath $(SYS_DISC))) \
		+FRAMES=$(SYS_FRAMES) +FRAME_OUT=$(DUO_SIM)/frame +FRAME_AT=$(SYS_FRAME_AT) $(SYS_ARGS)

clean:
	rm -rf $(BUILD_DIR)
