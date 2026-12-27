# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Neo Geo AES on the ZedBoard (Zynq-7000 XC7Z020; the PS only for its DDR), Vivado
# non-project flow.
#
#   make bit                     synthesis, place and route, bitstream (timing must be met)
#   make program [NG_CART=...]   ps7_init (the DDR), the cartridge and system ROM into the
#                                DDR, the bitstream, ps7_post_config: xsdb over J17 ("PROG")
#   make sim [SIM_FRAMES=n]      Verilator: ng_zed_core with a modelled DDR holding the
#                                demo; build/sim/frame.ppm is the last frame
#   make sim_check               sim, then from an SD card image, with BTNR held, a slow
#                                DDR, no descriptor
#   make sd_image [NG_CART=...]  build/sd/ng_sd.img: the card for the PmodSD in JA
#   make cart [NG_CART=...]      the DDR files only (build/cart/)
#
# NG_CART is the cartridge, as ROM files with MAME's names in one directory and a BIOS:
#   make program NG_CART="--bios <aes bios> --p <p1> [<p2>] --s <s1> --m <m1> \
#                         --c <c1> <c2> [<c3> <c4> ...] --v <v1> [<v2> ...]"
#   make program NG_CART="--bios <aes bios> --neo <game.neo or a .zip holding one>"
# (sw/ng_cart_image.py image). Without it the cartridge is the demo: sw/ng_zed_demo.s run
# as the system ROM (vasm), sw/ng_zed_demo_z80.s as the M ROM (sdasz80), and tiles from
# sw/ng_cart_image.py demo-gfx. ROMs are not stored here, and nothing in build/ is committed.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
NG_ROOT    := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(NG_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
ZED_ROOT   := $(abspath $(NG_ROOT)/..)
BUILD_DIR  := $(NG_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
XSDB       ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT   ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
PART       := xc7z020clg484-1
TOP        := ng_zedboard_top
XDC        := $(NG_ROOT)/syn/ng_zedboard.xdc
HW_SERVER  ?= localhost:3121
RUN_DIR    := $(BUILD_DIR)/$(TOP)
BIT        := $(RUN_DIR)/$(TOP).bit
DEFINES    := XILINX_VIVADO
SIM_FRAMES ?= 7

CART_DIR   := $(BUILD_DIR)/cart
DEMO_DIR   := $(BUILD_DIR)/demo
VASM       ?= $(IP_ROOT)/units/cpu/mot_68000/sw/bin/vasm
SDASZ80    ?= sdasz80
SDLDZ80    ?= sdldz80
IMAGE      := python3 $(NG_ROOT)/sw/ng_cart_image.py
DEMO_ARGS  := --be --bios $(DEMO_DIR)/ng_zed_demo.bin --p $(DEMO_DIR)/demo-p1.bin \
	--s $(DEMO_DIR)/demo-s1.s1 --m $(DEMO_DIR)/ng_zed_demo_z80.bin \
	--c $(DEMO_DIR)/demo-c1.c1 $(DEMO_DIR)/demo-c2.c2
NG_CART    ?=

# DDR addresses (ng_zed_mem)
ADDRS := c.bin@0x10000000 p.bin@0x14000000 v.bin@0x15000000 s.bin@0x16300000 \
	m.bin@0x16020000 bios.bin@0x16100000 desc.bin@0x16200000

include $(IP_ROOT)/units/consoles/ng/inc/ng_filelist.mk
USB_PAD := $(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(ZED_ROOT)/hdl/zedboard_usb_pad.sv
CORE_SOURCES := \
	$(ALL_VERILOG_HDL_FILES) \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(ZED_ROOT)/hdl/zedboard_volume.sv \
	$(ZED_ROOT)/hdl/zedboard_scanlines.sv \
	$(USB_PAD) \
	$(ZED_ROOT)/hdl/zedboard_sd_loader.sv \
	$(ZED_ROOT)/hdl/zedboard_ddr_writer.sv \
	$(NG_ROOT)/hdl/ng_zed_cache.sv \
	$(NG_ROOT)/hdl/ng_zed_mem.sv \
	$(NG_ROOT)/hdl/ng_vga_doubler.sv \
	$(NG_ROOT)/hdl/ng_zed_core.sv
SOURCES := $(CORE_SOURCES) \
	$(ZED_ROOT)/hdl/zedboard_ps7_hp0.sv \
	$(NG_ROOT)/hdl/ng_zedboard_top.sv

.PHONY: demo cart sd_image bit program boot sim sim_check stress_check banks_check clean FORCE

# The demo cartridge
demo: $(DEMO_DIR)/ng_zed_demo.bin $(DEMO_DIR)/ng_zed_demo_z80.bin $(DEMO_DIR)/demo-c1.c1
$(DEMO_DIR)/ng_zed_demo.bin: $(NG_ROOT)/sw/ng_zed_demo.s
	mkdir -p $(DEMO_DIR)
	$(VASM) -Fbin -m68000 -no-opt -quiet -L $(DEMO_DIR)/ng_zed_demo.lst -o $@ $<
$(DEMO_DIR)/ng_zed_demo_z80.bin: $(NG_ROOT)/sw/ng_zed_demo_z80.s
	mkdir -p $(DEMO_DIR)
	$(SDASZ80) -l -o $(DEMO_DIR)/ng_zed_demo_z80.rel $<
	$(SDLDZ80) -i $(DEMO_DIR)/ng_zed_demo_z80.ihx $(DEMO_DIR)/ng_zed_demo_z80.rel > /dev/null
	objcopy -Iihex -Obinary $(DEMO_DIR)/ng_zed_demo_z80.ihx $@
$(DEMO_DIR)/demo-c1.c1: $(NG_ROOT)/sw/ng_cart_image.py
	$(IMAGE) demo-gfx $(DEMO_DIR)
	head -c 1024 /dev/zero > $(DEMO_DIR)/demo-p1.bin

cart: $(if $(NG_CART),,demo) FORCE
	$(IMAGE) image $(CART_DIR) $(if $(NG_CART),$(NG_CART),$(DEMO_ARGS))

# The SD card image (tag NG): write it raw to a card for the PmodSD in JA
SD_IMG := $(BUILD_DIR)/sd/ng_sd.img
sd_image: cart
	mkdir -p $(BUILD_DIR)/sd
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(SD_IMG) NG $(addprefix $(CART_DIR)/,$(ADDRS))

bit:
	mkdir -p $(RUN_DIR)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(ALL_VERILOG_INCLUDE) > $(BUILD_DIR)/includes.f
	cd $(RUN_DIR) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) $(DEFINES)

program: cart
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) \
		$(addprefix $(CART_DIR)/,$(ADDRS))

# BOOT.BIN for the board's own SD slot (J12), instead of make program at each power-up: the
# same bitstream and DDR files, loaded by the FSBL (../boot)
boot: cart
	$(MAKE) --no-print-directory -C $(ZED_ROOT)/boot image BIT="$(BIT)" OUT=$(BUILD_DIR)/boot/BOOT.BIN \
		IMAGES="$(addprefix $(CART_DIR)/,$(ADDRS))"

# ng_zed_core with the modelled DDR (no MMCM, PS7 or ODDR)
SIM_DIR := $(BUILD_DIR)/sim
SIM_BIN := $(SIM_DIR)/obj_dir/Vng_zed_core_tb
SIM_RUN := cd $(SIM_DIR) && ./obj_dir/Vng_zed_core_tb +DIR=$(CART_DIR)
SIM_HVL := $(NG_ROOT)/hvl/ng_axi_ddr_model.sv $(ZED_ROOT)/hvl/zedboard_sd_card_model.sv \
	$(ZED_ROOT)/hvl/zedboard_axi_write_model.sv
$(SIM_BIN): $(CORE_SOURCES) $(NG_ROOT)/hvl/ng_zed_core_tb.sv $(SIM_HVL)
	mkdir -p $(SIM_DIR)
	$(VERILATOR) -sv --timing --binary -O3 -j $(VERILATOR_BUILD_JOBS) \
		-Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		--top-module ng_zed_core_tb $(addprefix -I,$(ALL_VERILOG_INCLUDE)) \
		--Mdir $(SIM_DIR)/obj_dir $(SIM_HVL) \
		$(NG_ROOT)/hvl/ng_zed_core_tb.sv $(CORE_SOURCES) > $(SIM_DIR)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(SIM_DIR)/build.log; exit 1; }

sim: cart $(SIM_BIN)
	$(SIM_RUN) +frames=$(SIM_FRAMES) +ppm=frame.ppm $(if $(NG_CART),+any_motion)

sim_check: sim sd_image
	cd $(SIM_DIR) && ./obj_dir/Vng_zed_core_tb +SD=$(SD_IMG) +frames=6
	cd $(SIM_DIR) && ./obj_dir/Vng_zed_core_tb +SD=$(SD_IMG) +btnc
	$(SIM_RUN) +frames=9 +right=4
	$(SIM_RUN) +frames=$(SIM_FRAMES) +lat_min=40 +lat_max=60
	$(SIM_RUN) +nodesc

# The demo built with STRESS=1 (96 more sprites, random tiles, all changing tile on the
# same lines) over a random 4 MB C ROM: every 16th line misses the cache in all 96 slots.
# Fails if any sprite line or fix row is late. STRESS_LAT="+lat_min=n +lat_max=n" (fast
# clocks from a burst's address to its first beat; 16-32 by default).
STRESS_DIR := $(BUILD_DIR)/stress
STRESS_LAT ?=
stress_check: $(SIM_BIN) demo
	mkdir -p $(STRESS_DIR)
	$(VASM) -Fbin -m68000 -no-opt -quiet -DSTRESS=1 -o $(STRESS_DIR)/ng_zed_stress.bin $(NG_ROOT)/sw/ng_zed_demo.s
	head -c 2097152 /dev/urandom > $(STRESS_DIR)/rnd-c1.c1
	head -c 2097152 /dev/urandom > $(STRESS_DIR)/rnd-c2.c2
	$(IMAGE) image $(STRESS_DIR)/cart --be --bios $(STRESS_DIR)/ng_zed_stress.bin --p $(DEMO_DIR)/demo-p1.bin \
		--s $(DEMO_DIR)/demo-s1.s1 --m $(DEMO_DIR)/ng_zed_demo_z80.bin \
		--c $(STRESS_DIR)/rnd-c1.c1 $(STRESS_DIR)/rnd-c2.c2
	cd $(SIM_DIR) && ./obj_dir/Vng_zed_core_tb +DIR=$(STRESS_DIR)/cart +stress +frames=6 $(STRESS_LAT)

# The cartridge types (FEAT-092, FEAT-097), with a self-written program: P ROM banks as each
# SMA chip numbers them and its check word, Garou's random number, Metal Slug X's questions,
# and a 512 KB S ROM banked by row; then the first image as an older tool would have laid it
# out (a 128 KB S ROM, its old place). BOARD in ng_zed_banks.s is the place in BANKS_TYPES.
# The runs are apart, so make -j runs them together.
BANKS_DIR   := $(BUILD_DIR)/banks
BANKS_TYPES := sma-green sma-white sma-garou mslugx
BANKS_RUNS  := $(addprefix banks_check_,$(BANKS_TYPES))
.PHONY: banks_gfx banks_check_old $(BANKS_RUNS)
banks_check: $(BANKS_RUNS) banks_check_old
banks_gfx: demo
	mkdir -p $(BANKS_DIR)
	$(IMAGE) banks-gfx $(BANKS_DIR)
$(BANKS_RUNS): banks_check_%: $(SIM_BIN) banks_gfx
	n=0; for t in $(BANKS_TYPES); do [ $$t = $* ] && break; n=$$((n + 1)); done; \
	    $(VASM) -Fbin -m68000 -no-opt -quiet -DBOARD=$$n -o $(BANKS_DIR)/$*.bin $(NG_ROOT)/sw/ng_zed_banks.s
	$(IMAGE) image $(BANKS_DIR)/$* --be --board $* --bios $(BANKS_DIR)/$*.bin --p $(BANKS_DIR)/banks-p1.bin \
	    --s $(BANKS_DIR)/banks-s1.s1 --m $(DEMO_DIR)/ng_zed_demo_z80.bin \
	    --c $(DEMO_DIR)/demo-c1.c1 $(DEMO_DIR)/demo-c2.c2
	cd $(SIM_DIR) && ./obj_dir/Vng_zed_core_tb +DIR=$(BANKS_DIR)/$* +banks +frames=$(if $(filter mslugx,$*),8,4)
banks_check_old: banks_check_sma-green
	cd $(SIM_DIR) && ./obj_dir/Vng_zed_core_tb +DIR=$(BANKS_DIR)/sma-green +banks +old_s +frames=4

clean:
	rm -rf $(BUILD_DIR)
