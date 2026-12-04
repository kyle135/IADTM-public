#----------------------------------------------------------------------------------------
# SNES on the ZedBoard (Zynq-7000 XC7Z020, PL only), Vivado non-project flow.
#
#   make bit                   ROM, then synthesis, place and route, bitstream (timing must be met)
#   make bit SNES_ROM=<path>   The same with a LoROM image of up to 32 KB built in
#   make program               Load it over the J17 USB-JTAG port
#
# The core and snes_board come from iadtm_ip/units/consoles/snes and the QMTECH EP4CGX150
# build; the demo cartridge from that build's sw/snes_demo_rom.py. Vivado runs in build/.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
SNES_ROOT  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(SNES_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
QMTECH     := $(IADTM_ROOT)/iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/snes
BUILD_DIR  := $(SNES_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO    := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
PART      := xc7z020clg484-1
TOP       := snes_zedboard_top
XDC       := $(SNES_ROOT)/syn/snes_zedboard.xdc
HW_SERVER ?= localhost:3121
SNES_ROM  ?=

SNES_HDL  := $(IP_ROOT)/units/consoles/snes/hdl
SOURCES := \
	$(IP_ROOT)/units/cpu/ricoh_5a22/hdl/rico_5a22.sv \
	$(IP_ROOT)/units/cpu/ricoh_5a22/hdl/ricoh_5a22_alu.sv \
	$(IP_ROOT)/units/cpu/ricoh_5a22/hdl/ricoh_5a22_core.sv \
	$(IP_ROOT)/units/cpu/ricoh_5a22/hdl/ricoh_5a22_decoder.sv \
	$(IP_ROOT)/units/cpu/ricoh_5a22/hdl/ricoh_5a22_instruction_register.sv \
	$(IP_ROOT)/units/cpu/ricoh_5a22/hdl/ricoh_5a22_register_file.sv \
	$(IP_ROOT)/units/cpu/sony_spc700/hdl/sony_spc700.sv \
	$(addprefix $(SNES_HDL)/, snes.sv snes_apu.sv snes_audio_sdm.sv snes_bbus.sv \
		snes_cart_map.sv snes_clkdiv.sv snes_cpu_io.sv snes_dma.sv snes_dsp.sv \
		snes_dsp_rate.sv snes_joypad.sv snes_joy_pins.sv snes_muldiv.sv snes_ppu.sv \
		snes_ppu_linebuf.sv snes_ppu_render.sv snes_timing.sv snes_vga_out.sv) \
	$(QMTECH)/hdl/snes_board.sv \
	$(QMTECH)/hdl/snes_cart_sdram.sv \
	$(QMTECH)/hdl/snes_uart_loader.sv \
	$(SNES_ROOT)/hdl/snes_sd_loader.sv \
	$(SNES_ROOT)/hdl/snes_zedboard_top.sv
INCLUDES := $(IP_ROOT)/units/cpu/ricoh_5a22/inc $(BUILD_DIR)

BIT := $(BUILD_DIR)/$(TOP)/$(TOP).bit

.PHONY: rom bit program clean sd_check

# The SD loader against a modelled card: an SDHC card with a LoROM image, a v1 card with a
# HiROM image, and a card without the marker (the loader must leave the ROM alone)
SD_SIM := $(BUILD_DIR)/sd_sim
sd_check:
	mkdir -p $(SD_SIM)
	$(VERILATOR) --binary --sv --timing --top-module snes_sd_loader_tb -Wall -Wno-fatal \
		--Mdir $(SD_SIM) -o sim $(SNES_ROOT)/hdl/snes_sd_loader.sv $(SNES_ROOT)/hvl/snes_sd_loader_tb.sv
	python3 $(QMTECH)/sw/snes_demo_rom.py --sfc $(SD_SIM)/lorom.sfc --size 131072
	python3 $(QMTECH)/sw/snes_demo_rom.py --sfc $(SD_SIM)/hirom.sfc --hirom --size 131072
	python3 $(SNES_ROOT)/sw/snes_sd_image.py $(SD_SIM)/lorom.sfc $(SD_SIM)/lorom.img
	python3 $(SNES_ROOT)/sw/snes_sd_image.py $(SD_SIM)/hirom.sfc $(SD_SIM)/hirom.img
	head -c 131584 /dev/zero > $(SD_SIM)/blank.img
	for i in lorom hirom blank; do python3 -c 'import sys; open(sys.argv[2],"w").write("\n".join("%02x" % b for b in open(sys.argv[1],"rb").read()) + "\n")' $(SD_SIM)/$$i.img $(SD_SIM)/$$i.hex; done
	$(SD_SIM)/sim +IMG=$(SD_SIM)/lorom.hex +EXPECT=loaded
	$(SD_SIM)/sim +IMG=$(SD_SIM)/hirom.hex +EXPECT=loaded +V1
	$(SD_SIM)/sim +IMG=$(SD_SIM)/blank.hex +EXPECT=none

# The ROM, and an include naming it for snes_board's $readmemh
rom:
	mkdir -p $(BUILD_DIR)
	python3 $(QMTECH)/sw/snes_demo_rom.py $(BUILD_DIR)/snes_rom.mif $(BUILD_DIR)/snes_rom.hex $(SNES_ROM)
	printf '`define SNES_ROM_HEX "%s"\n' "$(BUILD_DIR)/snes_rom.hex" > $(BUILD_DIR)/snes_rom_path.svh

bit: rom
	mkdir -p $(BUILD_DIR)/$(TOP)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(BUILD_DIR)/includes.f
	cd $(BUILD_DIR)/$(TOP) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) XILINX_VIVADO

program:
	cd $(BUILD_DIR)/$(TOP) && $(VIVADO) -source $(IP_ROOT)/tools/run_xilinx_program.tcl \
		-tclargs $(BIT) $(PART) $(HW_SERVER)

clean:
	rm -rf $(BUILD_DIR)
