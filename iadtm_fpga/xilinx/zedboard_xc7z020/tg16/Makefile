# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# TurboGrafx-16 on the ZedBoard (Zynq-7000 XC7Z020, PL only), Vivado non-project flow.
#
#   make bit                    the 8 KB test card, then synthesis, place and route, bitstream
#   make bit TG16_ROM=<path>    the same with a HuCard image (.pce) of up to 384 KB built in
#   make program                load it over the J17 ("PROG") USB-JTAG port
#
#   make sd_image TG16_ROM=<path>   build/sd/tg16_sd.img: the HuCard for the PmodSD in JA
#   make check                  oled_check and usb_pad_check; make hucard_sd_check the top
#                               loading a HuCard from a modelled card
#
# The TurboDuo and the SuperGrafx are on the QMTECH XC7K325T board
# (../../qmtech_xc7k325t/tg16) since 2026-12-27.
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
TOP       := tg16_zedboard_top
XDC       := $(TG16_ROOT)/syn/tg16_zedboard.xdc
DEFINES   ?=
HW_SERVER ?= localhost:3121
TG16_ROM  ?=
ZED_ROOT  := $(abspath $(TG16_ROOT)/..)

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
	$(ZED_ROOT)/hdl/zedboard_volume.sv \
	$(ZED_ROOT)/hdl/zedboard_scanlines.sv
# The USB pad (an SNES-style USB controller on the PMOD-USBHOST in JC)
USBH    := $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost
USB_PAD := $(addprefix $(USBH)/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) $(ZED_ROOT)/hdl/zedboard_usb_pad.sv
SOURCES += $(USB_PAD) $(ZED_ROOT)/hdl/zedboard_sd_loader.sv $(TG16_ROOT)/hdl/tg16_zedboard_top.sv
INCLUDES := $(BUILD_DIR)

BIT := $(BUILD_DIR)/$(TOP)/$(TOP).bit

.PHONY: rom sd_image bit program clean oled_check usb_pad_check check hucard_sd_check

rom:
	python3 $(TG16_ROOT)/sw/tg16_rom_image.py $(BUILD_DIR) $(if $(TG16_ROM),"$(TG16_ROM)")

# The SD card image, for the PmodSD in JA (tag TG16): TG16_ROM (or the test card) laid out as
# 384 KB.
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

program:
	cd $(BUILD_DIR)/$(TOP) && $(VIVADO) -source $(IP_ROOT)/tools/run_xilinx_program.tcl \
		-tclargs $(BIT) $(PART) $(HW_SERVER)

# Benches (Verilator; VERILATOR_HOME from tools.mk)
VERILATOR_BENCH := $(VERILATOR) --binary --sv --timing -O2 -Wno-fatal -Wno-TIMESCALEMOD -j 8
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
check: oled_check usb_pad_check

clean:
	rm -rf $(BUILD_DIR)
