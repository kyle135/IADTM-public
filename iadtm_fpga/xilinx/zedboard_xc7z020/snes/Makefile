# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# SNES on the ZedBoard (Zynq-7000 XC7Z020; the PS only for its DDR), Vivado non-project flow.
#
#   make bit                   ROM, then synthesis, place and route, bitstream (timing must be met)
#   make bit SNES_ROM=<path>   The same with a LoROM image of up to 32 KB built in
#   make program               ps7_init (the DDR), then the bitstream, over J17 USB-JTAG (xsdb)
#   make check                 sd_check, cart_check, then sys_check if SYS_ROM is given
#   make sys_check SYS_ROM=<path> [SYS_FRAMES=n]   A ROM through the cache from a modelled DDR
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
XSDB      ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT  ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
ZED_ROOT  := $(abspath $(SNES_ROOT)/..)

SNES_HDL  := $(IP_ROOT)/units/consoles/snes/hdl
USB_PAD   := $(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(ZED_ROOT)/hdl/zedboard_usb_pad.sv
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
	$(SNES_ROOT)/hdl/snes_ddr_cart.sv \
	$(ZED_ROOT)/hdl/zedboard_ps7_hp0.sv \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(ZED_ROOT)/hdl/zedboard_volume.sv \
	$(ZED_ROOT)/hdl/zedboard_scanlines.sv \
	$(USB_PAD) \
	$(SNES_ROOT)/hdl/snes_zedboard_top.sv
# The benches' SNES: the core and snes_board (no ZedBoard top: its PS7 is Vivado's)
SYS_SOURCES := $(filter-out %/snes_sd_loader.sv %/zedboard_ps7_hp0.sv %/i2c_master.sv %/adau1761_out.sv %/zedboard_volume.sv %/zedboard_scanlines.sv $(USB_PAD) %/snes_zedboard_top.sv,$(SOURCES))
INCLUDES := $(IP_ROOT)/units/cpu/ricoh_5a22/inc $(BUILD_DIR)

BIT := $(BUILD_DIR)/$(TOP)/$(TOP).bit

.PHONY: rom bit program clean sd_check cart_check sys_check check
VERILATOR_BENCH := $(VERILATOR) --binary --sv --timing -O2 -Wno-fatal -Wno-TIMESCALEMOD -j 8

# The SD loader against a modelled card: an SDHC card with a LoROM image, a v1 card with a
# HiROM image, and a card without the marker (the loader must leave the ROM alone); then
# the first two with MISO 150 ns late after SCLK falls (BUG-101: a sample at the rise
# allowed about 93)
SD_SIM := $(BUILD_DIR)/sd_sim
sd_check:
	mkdir -p $(SD_SIM)
	$(VERILATOR) --binary --sv --timing --top-module snes_sd_loader_tb -Wall -Wno-fatal \
		--Mdir $(SD_SIM) -o sim $(SNES_ROOT)/hdl/snes_sd_loader.sv $(SNES_ROOT)/hvl/snes_sd_loader_tb.sv
	python3 $(QMTECH)/sw/snes_demo_rom.py --sfc $(SD_SIM)/lorom.sfc --size 131072
	python3 $(QMTECH)/sw/snes_demo_rom.py --sfc $(SD_SIM)/hirom.sfc --hirom --size 131072
	head -c 32768 $(SD_SIM)/lorom.sfc > $(SD_SIM)/small.sfc
	python3 $(QMTECH)/sw/snes_demo_rom.py --sfc $(SD_SIM)/big.sfc --size 262144
	for i in lorom hirom small big; do python3 $(SNES_ROOT)/sw/snes_sd_image.py $(SD_SIM)/$$i.sfc $(SD_SIM)/$$i.img; done
	head -c 131584 /dev/zero > $(SD_SIM)/blank.img
	for i in lorom hirom small big blank; do python3 -c 'import sys; open(sys.argv[2],"w").write("\n".join("%02x" % b for b in open(sys.argv[1],"rb").read()) + "\n")' $(SD_SIM)/$$i.img $(SD_SIM)/$$i.hex; done
	$(SD_SIM)/sim +IMG=$(SD_SIM)/lorom.hex +EXPECT=loaded
	$(SD_SIM)/sim +IMG=$(SD_SIM)/hirom.hex +EXPECT=loaded +V1
	$(SD_SIM)/sim +IMG=$(SD_SIM)/small.hex +EXPECT=loaded
	$(SD_SIM)/sim +IMG=$(SD_SIM)/big.hex +EXPECT=none
	$(SD_SIM)/sim +IMG=$(SD_SIM)/blank.hex +EXPECT=none
	$(SD_SIM)/sim +IMG=$(SD_SIM)/lorom.hex +EXPECT=loaded +MISO_DLY=150
	$(SD_SIM)/sim +IMG=$(SD_SIM)/hirom.hex +EXPECT=loaded +V1 +MISO_DLY=150

# The DDR cartridge's cache against a modelled HP port (random handshakes and latency)
CART_SIM := $(BUILD_DIR)/cart_sim
cart_check:
	mkdir -p $(CART_SIM)
	$(VERILATOR_BENCH) --top-module snes_ddr_cart_tb --Mdir $(CART_SIM) -o sim \
		$(SNES_ROOT)/hdl/snes_ddr_cart.sv $(SNES_ROOT)/hvl/axi3_ddr_model.sv $(SNES_ROOT)/hvl/snes_ddr_cart_tb.sv
	$(CART_SIM)/sim

# A whole ROM run from the modelled DDR through the cache; frames in build/sys_sim/frame.*
# (sw/ppu_frame.py in iadtm_ip/units/consoles/snes makes PNGs of them)
SYS_SIM    := $(BUILD_DIR)/sys_sim
SYS_ROM    ?=
SYS_FRAMES ?= 350
sys_check:
	@test -n "$(SYS_ROM)" || { echo "usage: make sys_check SYS_ROM=<path to .sfc> [SYS_FRAMES=n]"; exit 2; }
	mkdir -p $(SYS_SIM)
	$(VERILATOR_BENCH) --top-module snes_zed_sys_tb --Mdir $(SYS_SIM) -o sim \
		$(addprefix -I,$(IP_ROOT)/units/cpu/ricoh_5a22/inc) $(SYS_SOURCES) \
		$(SNES_ROOT)/hvl/axi3_ddr_model.sv $(SNES_ROOT)/hvl/snes_zed_sys_tb.sv
	$(SYS_SIM)/sim +ROM=$(abspath $(SYS_ROM)) +FRAME_OUT=$(SYS_SIM)/frame +FRAME_AT=$(SYS_FRAMES) +FRAME_EVERY=50

check: sd_check cart_check $(if $(SYS_ROM),sys_check)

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

# ps7_init first (the cartridge is in the PS DDR), then the bitstream, then ps7_post_config
program:
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER)

clean:
	rm -rf $(BUILD_DIR)
