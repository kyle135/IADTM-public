# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# The Saturn on the QMTECH XC7K325T board: its test programs, card images and benches. The
# bitstream is the board's: make -C .. bit IMAGE=ss (program, dump and gpio likewise).
#
#   make sd_card [SS_BIOS=<path>] build/ss_sd.img, the card image: the BIOS, loaded at each
#                                start (dd it raw to the card)
#                                CART=1M or 4M: with that expansion RAM cartridge in the slot;
#                                AREA=J, T or U (the default): Japan, Asia NTSC, North America,
#                                to go with the BIOS
#   make load [SS_BIOS=<path>]   the same files over JTAG into the running image's DDR3, and
#                                start it without the card
#   make read                    the SH-2s' PCs, the status and the test's result words
#   SS_TEST=scu                  with sd_card, load, read, sim: the test "BIOS" is
#                                sw/cpu/scu.S (Saturn Gate 4: the SCU's DMA, timers and
#                                DSP) instead of the dual test
#   SS_TEST=devregs              the device registers and VDP2's memories (sw/cpu/devregs.S)
#   SS_TEST=vdp2                 four VDP2 pictures (sw/cpu/vdp2.S); make read SS_TEST=vdp2
#                                checks their CRCs
#   SS_TEST=vdp1                 four VDP1 pictures (sw/cpu/vdp1.S, Saturn Gate 6), likewise
#   SS_TEST=vdp2b, vdp1b         Gate 8's six and four pictures, likewise
#   SS_TEST=pad                  the two pads (sw/cpu/pad.S, Saturn Gate 9): a box for each
#                                button; `make read SS_TEST=pad` names those held;
#                                `make sim SS_TEST=pad` presses them on modelled USB controllers
#   SS_TEST=tone                 test tones (Saturn Gate 7 step 6): sw/cpu/snd_pcm.S starts the
#                                68000's sw/snd/snd_tone.s (a scale, A4 middle / right / left, a
#                                chord), round and round
#   SS_TEST=cd                   the CD block asked by the SH-2 (sw/cpu/cd.S, Saturn Gate 10 steps 5 to 7);
#                                needs DISC=<our test disc>
#   SS_TEST=slblank              the slave SH-2's H-blank and V-blank interrupts (sw/cpu/slblank.S)
#   SS_TEST=listdma              two of the SCU's DMA transfers, one right after the other (sw/cpu/listdma.S)
#   SS_TEST=cart                 the expansion RAM cartridge (sw/cpu/cart.S, Gate 12), with CART= (sim too)
#   SS_TEST=scu_probe            the SCU probe (sw/scu_probe) in WRAM-H, started by
#                                sw/cpu/wramh_boot.S; sim decodes its log
#   make sim                     Verilator: ss_qk7_core with a modelled DDR running the
#                                dual test (iadtm_ip/units/consoles/ss/sw/cpu/dual.S)
#   make top_sim                 the whole image, the card, DDR3 controller and DVI included:
#                                the dual test with SW2 pressed inside bursts, and the first
#                                of the VDP2 test's pictures (build/sim/top_vdp2.ppm)
#   make cdfw_sim                the CD block's firmware on its processor and sector buffer
#   make cdb_fw                  that firmware's program, hdl/ss_qk7_cdfw_pkg.sv (tracked), from
#                                its source; cdb_fw_check compares the two
#   make bios_disc SS_BIOS=<path> DISC=<image> [BIOS_ARGS=..]   your BIOS with a disc in simulation, the
#                                image's top with fast stand-ins around it: the CD commands and a picture
#                                every so many frames in build/bios_sim/<BIOS_RUN> (hvl/ss_qk7_bios_tb.sv)
#   make boot_disc CODES=<track> our test disc with a Saturn header, build/bios_sim/boot_disc/disc.img: a BIOS
#                                starts it (sw/cpu/disc_boot.S; CODES: the first track of a game disc of yours)
#   make sim_check               sim, then in the 352 mode, with DDR jitter, the probe's and
#                                the line doubler's benches (probe_sim, vga_sim), and top_sim
#
# The core is iadtm_ip/units/consoles/ss. Without SS_BIOS the "BIOS" is the dual test
# (both SH-2s; its result words in WRAM-H, which `make read` shows), with SS_CACHE=1 its
# cache on. SS_BIOS is a raw BIOS image (512 KB, as dumped: big-endian): BIOS images are
# not stored here, and nothing in build/ is committed.
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
SS_ROOT    := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(SS_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BOARD_ROOT := $(abspath $(SS_ROOT)/..)
ZED_ROOT   := $(abspath $(BOARD_ROOT)/../zedboard_xc7z020)
BUILD_DIR  := $(SS_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := sim

XILINX_VIVADO_VERSIONS ?= 2026.1
VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
HW_SERVER  ?= localhost:3121
PYTHON     ?= python3
SH_CROSS   ?= /NAS/tools/sh-elf/bin/sh-elf-

# The DDR3 as ss_qk7_core lays it out
DDR_BASE   := 0x02000000
WRAMH_BASE := 0x02200000

# The core's file list (ALL_VERILOG_HDL_FILES), then the board's
include $(IP_ROOT)/units/consoles/ss/inc/ss_filelist.mk
SS_CORE    := $(IP_ROOT)/units/consoles/ss
CORE_SOURCES := $(call uniq,$(ALL_VERILOG_HDL_FILES)) $(SS_ROOT)/hdl/ss_vga_doubler.sv \
                $(SS_ROOT)/hdl/ss_qk7_core.sv
INCLUDES     := $(call uniq,$(ALL_VERILOG_INCLUDE))
# The CD block's processor
ALL_VERILOG_HDL_FILES :=
ALL_VERILOG_INCLUDE :=
include $(IP_ROOT)/units/cpu/mips32_1/inc/mips32_1_filelist.mk
MIPS_SOURCES  := $(call uniq,$(ALL_VERILOG_HDL_FILES))
MIPS_INCLUDES := $(call uniq,$(ALL_VERILOG_INCLUDE))

#----------------------------------------------------------------------------------------
# The test "BIOS": sw/cpu/$(SS_TEST).S (dual, or scu for Gate 4), and the WRAM-H words
# it starts from (CFG = SS_CACHE; scu.S does not read it)
#----------------------------------------------------------------------------------------
SS_CACHE   ?= 1
SS_TEST    ?= dual
TEST_DIR   := $(BUILD_DIR)/test
BOOT_PROG  := $(if $(filter scu_probe,$(SS_TEST)),wramh_boot,$(if $(filter tone,$(SS_TEST)),snd_pcm,$(SS_TEST)))
IMG_NAME   := $(if $(filter tone,$(SS_TEST)),tone,$(BOOT_PROG))
DUAL_BIN   := $(TEST_DIR)/$(IMG_NAME).bin
SS_BIOS    ?=

# SS_TEST=tone (Gate 7 step 6): sw/cpu/snd_pcm.S starts the 68000's sw/snd/snd_tone.s,
# attached at H'4000: test tones that play until reset
VASM       ?= $(IP_ROOT)/units/cpu/mot_68000/sw/tools/vasm/vasmm68k_mot
ifeq ($(SS_TEST),tone)
TONE_BIN   := $(TEST_DIR)/snd_tone.bin
$(TONE_BIN): $(SS_CORE)/sw/snd/snd_tone.s
	mkdir -p $(TEST_DIR)
	$(VASM) -Fbin -m68000 -no-opt -quiet -o $@ $<
BOOT_ATTACH := --attach $(TONE_BIN)@4000
endif

$(DUAL_BIN): $(SS_CORE)/sw/cpu/$(BOOT_PROG).S $(SS_CORE)/sw/cpu/sh2_test.inc $(TONE_BIN)
	mkdir -p $(TEST_DIR)
	$(PYTHON) $(SS_CORE)/sw/tools/mk_ss_rom.py $(BOOT_PROG) --out $(TEST_DIR)/$(IMG_NAME).hex \
	    --bin $@ --build $(TEST_DIR)/programs --cross $(SH_CROSS) $(BOOT_ATTACH)

ifeq ($(SS_TEST),scu_probe)
# The probe at WRAM-H H'4000 (H'0600_4000), and "QUIC" at H'C_FFF0: step 0 times one
# frame instead of 16
PROBE_OBJ  := $(TEST_DIR)/scu_probe
WRAMH_BIN  := $(TEST_DIR)/wramh_scu_probe.bin
.PHONY: $(WRAMH_BIN)
$(WRAMH_BIN):
	$(MAKE) -C $(SS_CORE) scu_probe SCU_PROBE_DIR=$(PROBE_OBJ)
	$(PYTHON) -c 'import sys; p = open(sys.argv[2], "rb").read(); b = bytearray(0xD0000); b[0x4000:0x4000 + len(p)] = p; b[0xCFFF0:0xCFFF4] = b"QUIC"; open(sys.argv[1], "wb").write(b)' $@ $(PROBE_OBJ)/scu_probe.bin
else
# 4 KB of zeros with CFG (WRAM-H H'120, big-endian) = SS_CACHE
WRAMH_BIN  := $(TEST_DIR)/wramh_cache$(SS_CACHE).bin
$(WRAMH_BIN):
	mkdir -p $(TEST_DIR)
	$(PYTHON) -c 'import sys; b = bytearray(4096); b[0x120:0x124] = int(sys.argv[2]).to_bytes(4, "big"); open(sys.argv[1], "wb").write(b)' $@ $(SS_CACHE)
endif

ifeq ($(strip $(SS_BIOS)),)
IMAGE_DEPS := $(DUAL_BIN) $(WRAMH_BIN)
IMAGES     := $(DUAL_BIN)@$(DDR_BASE) $(WRAMH_BIN)@$(WRAMH_BASE)
else
IMAGE_DEPS :=
IMAGES     := "$(SS_BIOS)@$(DDR_BASE)"
endif

#----------------------------------------------------------------------------------------
# The board
#----------------------------------------------------------------------------------------
SD_IMAGE   := $(BUILD_DIR)/ss_sd.img
# Backup RAM's file, 32 KB, on the card at the image's end: SAVE=<file> gives one read back from a
# card, else it is blank; SAVE=none leaves it out, nothing is saved then
SAVE       ?=
SAVE_ADR   := 0x02300000
SAVE_BLANK := $(BUILD_DIR)/backup_blank.bin
# DISC=<image>: a disc behind it all (iadtm_ip/units/consoles/ss/sw/tools/ss_disc_image.py);
# without one a blank block, so that what the card had there before is not taken for a disc
DISC       ?=
DISC_FILE  := $(if $(DISC),$(DISC),$(BUILD_DIR)/no_disc.bin)
$(BUILD_DIR)/no_disc.bin:
	mkdir -p $(BUILD_DIR)
	head -c 512 /dev/zero > $@
# CART=1M or 4M: the expansion RAM cartridge (Gate 12); AREA=J, T or U: the SMPC's area code. Two
# bytes that the image's top looks for; without the two no file
CART       ?=
CART_KIND  := $(if $(filter 1M,$(CART)),1,$(if $(filter 4M,$(CART)),2,$(if $(CART),$(error CART is 1M or 4M),0)))
AREA       ?=
AREA_CODE  := $(if $(filter J,$(AREA)),1,$(if $(filter T,$(AREA)),2,$(if $(filter-out U,$(AREA)),$(error AREA is J, T or U),4)))
SLOT_ADR   := 0x02310000
SLOT_FILE  := $(if $(CART)$(AREA),$(BUILD_DIR)/slot_$(CART_KIND)$(AREA_CODE).bin)
$(BUILD_DIR)/slot_%.bin:
	mkdir -p $(BUILD_DIR)
	printf '\$(CART_KIND)\$(AREA_CODE)' > $@
# The same over JTAG: bit 9, a start without the card, 13:12 and 15:14
START_WORD := $(shell printf '0x%x' $$((0x200 | $(CART_KIND) << 12 | $(AREA_CODE) % 4 << 14)))
SAVE_FILE  := $(if $(filter none,$(SAVE)),,$(if $(SAVE),$(SAVE),$(SAVE_BLANK)))
$(SAVE_BLANK):
	mkdir -p $(BUILD_DIR)
	head -c 32768 /dev/zero > $@
sd_card: $(IMAGE_DEPS) $(SAVE_FILE) $(SLOT_FILE) $(if $(DISC),,$(DISC_FILE))
	mkdir -p $(BUILD_DIR)
	@[ -z "$(SAVE_FILE)" ] || [ "$$(stat -c %s "$(SAVE_FILE)")" = 32768 ] || { echo "$(SAVE_FILE): not 32768 bytes"; exit 1; }
	$(PYTHON) $(ZED_ROOT)/sw/zedboard_sd_image.py $(SD_IMAGE) SATURN $(IMAGES) $(if $(SLOT_FILE),$(SLOT_FILE)@$(SLOT_ADR)) $(if $(SAVE_FILE),"$(SAVE_FILE)@$(SAVE_ADR)") --after "$(DISC_FILE)"
	@[ -z "$(SAVE_FILE)" ] || { n=$$(( ($$(stat -c %s $(SD_IMAGE)) - $$(stat -c %s "$(DISC_FILE)")) / 512 - 64 )); \
		echo "Backup RAM: 64 blocks from block $$n. Off the card: sudo dd if=/dev/sdX of=backup.bin bs=512 skip=$$n count=64"; }

# Hold the console, load, let it go without the card
load: $(IMAGE_DEPS)
	$(MAKE) --no-print-directory -C $(BOARD_ROOT) gpio IMAGE=ss VALUE=0x300
	$(MAKE) --no-print-directory -C $(BOARD_ROOT) load IMAGE=ss FILES="$(patsubst "%",%,$(IMAGES))"
	$(MAKE) --no-print-directory -C $(BOARD_ROOT) gpio IMAGE=ss VALUE=$(START_WORD)

read:
	mkdir -p $(BUILD_DIR)
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_read.log -source $(SS_ROOT)/sw/ss_read.tcl -tclargs $(HW_SERVER) $(SS_TEST)

#----------------------------------------------------------------------------------------
# Simulation: ss_qk7_core and the modelled DDR. The latencies are the ones measured
# on the ZedBoard's DDR 2026-12-16 (in fabric clocks), as in the core's Makefile; this
# board's DDR3 is modelled in top_sim and is to be measured (make read IMAGE=probe).
#----------------------------------------------------------------------------------------
SS_DDR_RLAT   ?= 14
SS_DDR_RGAP   ?= 1
SS_DDR_WLAT   ?= 8
SS_DDR_JITTER ?= 0
SIM_EXTRA     ?= $(if $(filter scu_probe,$(SS_TEST)),+TIMEOUT=2000000000,)$(if $(filter cart,$(SS_TEST)),+CART=$(CART_KIND),)
DDR_ARGS       = +DDR_RLAT=$(SS_DDR_RLAT) +DDR_RGAP=$(SS_DDR_RGAP) +DDR_WLAT=$(SS_DDR_WLAT)
SIM_DIR    := $(BUILD_DIR)/sim
SIM_BIN    := $(SIM_DIR)/obj_dir/Vss_qk7_core_tb
DDR_MODEL  := $(SS_CORE)/hvl/ss_axi_ddr_model.sv $(SS_CORE)/hvl/ss_axi_hp_model.sv

$(SIM_BIN): $(CORE_SOURCES) $(DDR_MODEL) $(SS_ROOT)/hvl/ss_qk7_core_tb.sv
	mkdir -p $(SIM_DIR)
	$(VERILATOR) -sv --timing --binary -O3 -j $(VERILATOR_BUILD_JOBS) \
		-Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		--top-module ss_qk7_core_tb $(addprefix -I,$(INCLUDES)) \
		--Mdir $(SIM_DIR)/obj_dir $(DDR_MODEL) $(SS_ROOT)/hvl/ss_qk7_core_tb.sv \
		$(CORE_SOURCES) > $(SIM_DIR)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(SIM_DIR)/build.log; exit 1; }

SIM_RUN = cd $(SIM_DIR) && ./obj_dir/Vss_qk7_core_tb +BIOS=$(DUAL_BIN) +WRAMH=$(WRAMH_BIN) \
	+TEST=$(SS_TEST)

sim: $(SIM_BIN) $(DUAL_BIN) $(WRAMH_BIN)
	$(SIM_RUN) $(DDR_ARGS) +DDR_JITTER=$(SS_DDR_JITTER) $(SIM_EXTRA)
ifeq ($(SS_TEST),scu_probe)
	$(PYTHON) $(SS_CORE)/sw/scu_probe/scu_probe_log.py $(SIM_DIR)/scu_probe_ram.bin \
	    --check-dsp
endif

sim_check: sim probe_sim vga_sim card_sim cdbuf_sim cdb_fw_check cdfw_sim top_sim save_sim
	$(SIM_RUN) $(DDR_ARGS) +DDR_JITTER=$(SS_DDR_JITTER) +CLK352=1
	$(SIM_RUN) $(DDR_ARGS) +DDR_JITTER=4 +verilator+seed+5

#----------------------------------------------------------------------------------------
# The whole image as the board's Makefile has it, on the timed model of the DDR3 controller
#----------------------------------------------------------------------------------------
TOP_SIM    := $(BUILD_DIR)/top_sim
TOP_BIN    := $(TOP_SIM)/obj_dir/Vss_qk7_tb
TOP_SOURCES := $(shell $(MAKE) -s --no-print-directory -C $(BOARD_ROOT) print_sources IMAGE=ss) \
	$(addprefix $(BOARD_ROOT)/hvl/, bscane2_model.sv qk7_ui_model.sv ddr3_mig_timed_model.sv) \
	$(BOARD_ROOT)/tg16/hvl/tg16_sd_card_model.sv $(ZED_ROOT)/hvl/zedboard_sd_card_model.sv $(SS_ROOT)/hvl/ss_qk7_tb.sv
VDP2_CRC   := A3E362F2

$(TOP_BIN): $(TOP_SOURCES)
	mkdir -p $(TOP_SIM)
	$(VERILATOR) --binary --timing -sv -O3 -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD \
		--timescale-override 1ns/1fs -j $(VERILATOR_BUILD_JOBS) --top-module ss_qk7_tb \
		$(addprefix -I,$(INCLUDES) $(MIPS_INCLUDES)) --Mdir $(TOP_SIM)/obj_dir $(TOP_SOURCES) > $(TOP_SIM)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(TOP_SIM)/build.log; exit 1; }

# The backup RAM run's own build: 2^20 clocks before a save, the card's clock twice as fast
SAVE_BIN   := $(TOP_SIM)/obj_save/Vss_qk7_tb
$(SAVE_BIN): $(TOP_SOURCES)
	mkdir -p $(TOP_SIM)
	$(VERILATOR) --binary --timing -sv -O3 -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD \
		--timescale-override 1ns/1fs -j $(VERILATOR_BUILD_JOBS) --top-module ss_qk7_tb \
		-GSD_HALF=2 -GSAVE_QUIET=20 \
		$(addprefix -I,$(INCLUDES) $(MIPS_INCLUDES)) --Mdir $(TOP_SIM)/obj_save $(TOP_SOURCES) > $(TOP_SIM)/build_save.log 2>&1 \
		|| { grep -m10 -E '%Error' $(TOP_SIM)/build_save.log; exit 1; }

# Backup RAM kept on the card (Gate 9, sw/cpu/backup.S)
.PHONY: save_sim
save_sim: $(SAVE_BIN)
	$(MAKE) -s --no-print-directory sd_card SS_BIOS= SS_TEST=backup SAVE= SD_IMAGE=$(TOP_SIM)/backup.img
	@cd $(TOP_SIM); ./obj_save/Vss_qk7_tb +TEST=backup +SD=backup.img > top_backup.log 2>&1; \
		grep -hE '^(PASS|FAIL|\[FAIL\]|start)' top_backup.log; grep -q '^PASS' top_backup.log

# The card shared by the loader, the save writer and the disc reader (Gate 10 step 2), with our
# test disc behind the image: an SDHC and an SDSC card at once
CARD_SIM   := $(BUILD_DIR)/card_sim
CARD_SOURCES := $(SS_ROOT)/hdl/ss_qk7_card.sv $(BOARD_ROOT)/tg16/hdl/tg16_sd_disc.sv \
	$(addprefix $(ZED_ROOT)/hdl/, zedboard_sd_loader.sv zedboard_sd_save.sv zedboard_sd_saver.sv) \
	$(ZED_ROOT)/hvl/zedboard_sd_card_model.sv $(SS_ROOT)/hvl/ss_qk7_card_tb.sv
.PHONY: card_sim
$(CARD_SIM)/card.img: $(addprefix $(SS_CORE)/sw/tools/, ss_test_disc.py ss_disc_image.py) $(ZED_ROOT)/sw/zedboard_sd_image.py
	mkdir -p $(CARD_SIM)
	$(PYTHON) $(SS_CORE)/sw/tools/ss_test_disc.py $(CARD_SIM) > /dev/null
	$(PYTHON) $(SS_CORE)/sw/tools/ss_disc_image.py $(CARD_SIM)/test.cue $(CARD_SIM)/disc.img > /dev/null
	head -c 20000 /dev/urandom > $(CARD_SIM)/file.bin
	head -c 32768 /dev/urandom > $(CARD_SIM)/save.bin
	$(PYTHON) $(ZED_ROOT)/sw/zedboard_sd_image.py $(CARD_SIM)/card.img SATURN $(CARD_SIM)/file.bin@$(DDR_BASE) \
		$(CARD_SIM)/save.bin@$(SAVE_ADR) --after $(CARD_SIM)/disc.img > /dev/null
card_sim: $(CARD_SIM)/card.img
	mkdir -p $(CARD_SIM)
	$(VERILATOR) --binary --timing -sv -O3 -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
		--top-module ss_qk7_card_tb --Mdir $(CARD_SIM)/obj_dir $(CARD_SOURCES) > $(CARD_SIM)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(CARD_SIM)/build.log; exit 1; }
	@cd $(CARD_SIM); rm -f hc.log v1.log; for v in hc v1; do ./obj_dir/Vss_qk7_card_tb +SD=card.img +DISC=105 +sd_$$v > $$v.log 2>&1 & done; wait; \
		grep -hE '^(PASS|FAIL|a sector)' hc.log v1.log; grep -q '^PASS' hc.log && grep -q '^PASS' v1.log

# The sector buffer behind it (Gate 10 step 2), on the board's memory port with the timed model
CDBUF_SOURCES := $(filter-out %/ss_qk7_card_tb.sv,$(CARD_SOURCES)) $(SS_ROOT)/hdl/ss_qk7_cdbuf.sv \
	$(ZED_ROOT)/hdl/zedboard_ddr_writer.sv $(addprefix $(BOARD_ROOT)/hdl/, qk7_axi_merge.sv qk7_async_fifo.sv \
	qk7_sync_fifo.sv qk7_hp_port.sv qk7_hp_bridge.sv qk7_jtag_mem.sv qk7_ddr3_hp.sv) \
	$(addprefix $(BOARD_ROOT)/hvl/, bscane2_model.sv qk7_ui_model.sv ddr3_mig_timed_model.sv qk7_axi_traffic.sv) \
	$(SS_ROOT)/hvl/ss_qk7_cdbuf_tb.sv
.PHONY: cdbuf_sim
cdbuf_sim: $(CARD_SIM)/card.img
	mkdir -p $(CARD_SIM)
	$(VERILATOR) --binary --timing -sv -O3 -CFLAGS "-O2 -march=native" -MAKEFLAGS "OPT_FAST=-O2" \
		-Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
		--top-module ss_qk7_cdbuf_tb --Mdir $(CARD_SIM)/obj_cdbuf $(CDBUF_SOURCES) > $(CARD_SIM)/build_cdbuf.log 2>&1 \
		|| { grep -m10 -E '%Error' $(CARD_SIM)/build_cdbuf.log; exit 1; }
	@cd $(CARD_SIM); rm -f b_hc.log b_v1.log; for v in hc v1; do ./obj_cdbuf/Vss_qk7_cdbuf_tb +SD=card.img +DISC=105 +sd_$$v > b_$$v.log 2>&1 & done; wait; \
		grep -hE '^(PASS|FAIL|\[FAIL\]|[12]x:|a sector)' b_hc.log b_v1.log; grep -q '^PASS' b_hc.log && grep -q '^PASS' b_v1.log

# The CD block's firmware (Gate 10 step 4), for ss_qk7_cdcpu: 32 KB, and no initialised data,
# since a reset does not load the memory again
MIPS_CROSS ?= /NAS/tools/mips-elf/bin/mips-elf-
CDFW_DIR   := $(SS_CORE)/sw/cdblock
CDFW_SRC   := $(wildcard $(CDFW_DIR)/*)
CDFW_PKG   := $(SS_ROOT)/hdl/ss_qk7_cdfw_pkg.sv
CDFW_SIM   := $(BUILD_DIR)/cdfw_sim
CDFW_CC     = $(MIPS_CROSS)gcc -EL -std=gnu11 -Wall -Wextra -G0 -mips32r2 -msoft-float -mno-abicalls -fno-pic \
	-nostartfiles -fwhole-program -I$(CDFW_DIR) -Wl,--defsym=RAM_SIZE=$(1),--defsym=ALLOW_DATA=$(2),-T,$(CDFW_DIR)/fw.ld
$(CDFW_SIM)/fw.sv: $(CDFW_SRC) $(SS_CORE)/sw/tools/mk_cdb_fw.py
	mkdir -p $(CDFW_SIM)
	$(call CDFW_CC,32768,0) -Os -o $(CDFW_SIM)/fw.elf $(CDFW_DIR)/fw_start.S $(CDFW_DIR)/fw.c -lc -lgcc
	$(MIPS_CROSS)objcopy -O binary $(CDFW_SIM)/fw.elf $(CDFW_SIM)/fw.bin
	$(PYTHON) $(SS_CORE)/sw/tools/mk_cdb_fw.py $(CDFW_SIM)/fw.bin $@
.PHONY: cdb_fw cdb_fw_check cdfw_sim
cdb_fw: $(CDFW_SIM)/fw.sv
	cp $< $(CDFW_PKG)
cdb_fw_check: $(CDFW_SIM)/fw.sv
	@tr -d '\r' < $(CDFW_PKG) | cmp $< - && echo "PASS: ss_qk7_cdfw_pkg.sv is fw.c's program"

# On the simulated processor, with 256 KB: the firmware with its test port, against our test disc,
# without and with jitter; and the step 3 command checks (cdb_test.py), compiled for it
$(CDFW_SIM)/fwt.hex $(CDFW_SIM)/hostm.hex: $(CDFW_SIM)/%.hex: $(CDFW_SRC)
	mkdir -p $(CDFW_SIM)
	$(call CDFW_CC,262144,1) $(if $(filter fwt,$*),-Os -DCDB_TEST -DPERIOD=47040u,-O2) -o $(CDFW_SIM)/$*.elf \
		$(CDFW_DIR)/fw_start.S $(CDFW_DIR)/$(if $(filter fwt,$*),fw,cdb_host).c -lc -lgcc
	$(MIPS_CROSS)objcopy -O binary $(CDFW_SIM)/$*.elf $(CDFW_SIM)/$*.bin
	$(PYTHON) $(IADTM_ROOT)/iadtm_fpga/altera/cyclone_iv/a-e4gx75/sw/fw/tools/bin_to_word_hex.py \
		--endian little $(CDFW_SIM)/$*.bin $@
CDFW_SOURCES := $(MIPS_SOURCES) $(CDFW_PKG) \
	$(addprefix $(SS_ROOT)/hdl/, ss_qk7_cdxfer.sv ss_qk7_cdcpu.sv ss_qk7_cdbuf.sv) $(ZED_ROOT)/hdl/zedboard_ddr_writer.sv \
	$(SS_CORE)/hdl/ss_cdblock.sv \
	$(SS_CORE)/hvl/ss_axi_hp_model.sv $(SS_ROOT)/hvl/ss_qk7_cdcpu_tb.sv
CDFW_BIN   := $(CDFW_SIM)/obj_dir/Vss_qk7_cdcpu_tb
$(CDFW_BIN): $(CDFW_SOURCES)
	mkdir -p $(CDFW_SIM)
	$(VERILATOR) --binary --timing -sv -O3 -CFLAGS "-O2 -march=native" -MAKEFLAGS "OPT_FAST=-O2" \
		-Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) $(addprefix -I,$(MIPS_INCLUDES)) \
		--top-module ss_qk7_cdcpu_tb --Mdir $(CDFW_SIM)/obj_dir $(CDFW_SOURCES) > $(CDFW_SIM)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(CDFW_SIM)/build.log; exit 1; }
CDFW_TEST   = cd $(CDFW_SIM) && $(PYTHON) $(SS_CORE)/sw/tools/cdb_fw_test.py $(CDFW_BIN) fwt.hex $(CARD_SIM)/disc.img
.PHONY: cdfw_disc cdfw_jitter cdfw_host
cdfw_disc cdfw_jitter: $(CDFW_BIN) $(CDFW_SIM)/fwt.hex $(CARD_SIM)/card.img
	mkdir -p $(CDFW_SIM)/$@
	@$(CDFW_TEST) $@ $(if $(filter %jitter,$@),+HP_JITTER=6) > $(CDFW_SIM)/$@.log 2>&1; r=$$?; \
		echo "$@: $$(tail -n 1 $(CDFW_SIM)/$@.log)"; exit $$r
cdfw_host: $(CDFW_BIN) $(CDFW_SIM)/hostm.hex
	printf '#!/bin/sh\nexec $(CDFW_BIN) +HEX=$(CDFW_SIM)/hostm.hex\n' > $(CDFW_SIM)/host.sh
	chmod +x $(CDFW_SIM)/host.sh
	@cd $(CDFW_SIM) && $(PYTHON) $(SS_CORE)/sw/tools/cdb_test.py ./host.sh --runs 12 > $@.log 2>&1; r=$$?; \
		echo "$@: $$(tail -n 1 $@.log)"; exit $$r
# The disc's files, byte for byte (Gate 10 step 6): a part of cdfw_disc and cdfw_jitter
.PHONY: disc_check
disc_check: $(CDFW_BIN) $(CDFW_SIM)/fwt.hex $(CARD_SIM)/card.img
	mkdir -p $(CDFW_SIM)/$@
	@$(CDFW_TEST) $@ --only=host_files
# All three side by side
cdfw_sim: $(CDFW_BIN) $(CDFW_SIM)/fwt.hex $(CDFW_SIM)/hostm.hex $(CARD_SIM)/card.img
	@$(MAKE) -s --no-print-directory -j 3 cdfw_disc cdfw_jitter cdfw_host

# All runs at once
top_sim: $(TOP_BIN) $(CARD_SIM)/card.img
	$(MAKE) -s --no-print-directory sd_card SS_BIOS= SS_TEST=dual SAVE=none DISC=$(CARD_SIM)/disc.img SD_IMAGE=$(TOP_SIM)/dual.img
	$(MAKE) -s --no-print-directory sd_card SS_BIOS= SS_TEST=vdp2 SAVE=none DISC= SD_IMAGE=$(TOP_SIM)/vdp2.img
	$(MAKE) -s --no-print-directory sd_card SS_BIOS= SS_TEST=cd SAVE=none DISC=$(CARD_SIM)/disc.img SD_IMAGE=$(TOP_SIM)/cd.img
	$(MAKE) -s --no-print-directory sd_card SS_BIOS= SS_TEST=cart SAVE=none DISC= CART=4M AREA=J SD_IMAGE=$(TOP_SIM)/cart.img
	$(MAKE) -s --no-print-directory sd_card SS_BIOS= SS_TEST=listdma SAVE=none DISC= SD_IMAGE=$(TOP_SIM)/listdma.img
	$(MAKE) -s --no-print-directory sd_card SS_BIOS= SS_TEST=slblank SAVE=none DISC= SD_IMAGE=$(TOP_SIM)/slblank.img
	@cd $(TOP_SIM); for t in dual vdp2 cd cart listdma slblank; do ./obj_dir/Vss_qk7_tb +TEST=$$t +SD_IMAGE=$$t.img \
		+DISC=$(CARD_SIM)/disc.img +CRC=$(VDP2_CRC) +PPM=top_$$t.ppm > top_$$t.log 2>&1 & done; wait; \
		grep -hE '^(PASS|FAIL|\[FAIL\])' top_dual.log top_vdp2.log top_cd.log top_cart.log top_listdma.log top_slblank.log; \
		grep -q '^PASS' top_dual.log && grep -q '^PASS' top_vdp2.log && grep -q '^PASS' top_cd.log && grep -q '^PASS' top_cart.log && grep -q '^PASS' top_listdma.log && grep -q '^PASS' top_slblank.log

# The user's BIOS with a disc (Gate 10 step 7), the image's top with fast stand-ins around it:
# SS_BIOS=<dump> DISC=<image>, BIOS_ARGS the bench's plusargs. BIOS_RUN names the run's directory
BIOS_SIM   := $(BUILD_DIR)/bios_sim
BIOS_BIN   := $(BIOS_SIM)/obj_dir/Vss_qk7_bios_tb
BIOS_RUN   ?= run
BIOS_ARGS  ?=
BIOS_OUT   := $(addsuffix .sv, qk7_clk_rst qk7_console_clk qk7_ddr3_hp qk7_hp_port qk7_hp_bridge qk7_jtag_mem qk7_line_scaler \
	qk7_dvi_out zedboard_usb_pad ss_qk7_card adau1761_out tg16_sd_card_model zedboard_sd_card_model bscane2_model \
	qk7_ui_model ddr3_mig_timed_model ss_qk7_tb)
BIOS_SOURCES := $(foreach f,$(TOP_SOURCES),$(if $(filter $(BIOS_OUT),$(notdir $(f))),,$(f))) \
	$(SS_ROOT)/hvl/ss_qk7_fast_models.sv $(SS_ROOT)/hvl/ss_qk7_bios_tb.sv
$(BIOS_BIN): $(BIOS_SOURCES)
	mkdir -p $(BIOS_SIM)
	$(VERILATOR) --binary --timing -sv -O3 --x-assign fast --x-initial fast --no-assert -CFLAGS "-O3 -march=native" \
		-MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1" -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) --top-module ss_qk7_bios_tb \
		$(addprefix -I,$(INCLUDES) $(MIPS_INCLUDES)) --Mdir $(BIOS_SIM)/obj_dir $(BIOS_SOURCES) > $(BIOS_SIM)/build.log 2>&1 \
		|| { grep -m10 -E '%Error|error:' $(BIOS_SIM)/build.log; exit 1; }
# Our own bootable disc. Sega's security and area codes come from CODES, a disc of the user's
BOOT_DISC  := $(BIOS_SIM)/boot_disc
.PHONY: boot_disc bios_disc
boot_disc:
	@test -n "$(CODES)" || { echo "make boot_disc CODES=<the first track of a Saturn game disc of yours>"; exit 1; }
	mkdir -p $(BOOT_DISC)
	$(SH_CROSS)gcc -nostdlib -m2 -mb -Wl,--section-start=.aip=0x06002E20,--section-start=.first=0x06010000,-e,0x06010000 \
		-Wl,--defsym=first_longs=25000 -o $(BOOT_DISC)/boot.elf $(SS_CORE)/sw/cpu/disc_boot.S
	$(SH_CROSS)objcopy -O binary -j .aip $(BOOT_DISC)/boot.elf $(BOOT_DISC)/aip.bin
	$(SH_CROSS)objcopy -O binary -j .first $(BOOT_DISC)/boot.elf $(BOOT_DISC)/first.bin
	$(PYTHON) $(SS_CORE)/sw/tools/ss_test_disc.py $(BOOT_DISC) --boot $(BOOT_DISC)/aip.bin $(BOOT_DISC)/first.bin --codes "$(CODES)"
	$(PYTHON) $(SS_CORE)/sw/tools/ss_disc_image.py $(BOOT_DISC)/test.cue $(BOOT_DISC)/disc.img
bios_disc: $(BIOS_BIN)
	@test -n "$(SS_BIOS)" || { echo "make bios_disc SS_BIOS=<path to a 512 KB Saturn BIOS> [DISC=<image>]"; exit 1; }
	mkdir -p $(BIOS_SIM)/$(BIOS_RUN)
	cd $(BIOS_SIM)/$(BIOS_RUN) && $(BIOS_BIN) +BIOS="$(abspath $(SS_BIOS))" $(if $(DISC),+DISC="$(abspath $(DISC))") $(BIOS_ARGS) > log; \
		grep -E '^(PASS|FAIL|\[FAIL\])' log; grep -q '^PASS' log

VGA_SIM := $(BUILD_DIR)/vga_sim
vga_sim:
	mkdir -p $(VGA_SIM)
	$(VERILATOR) -sv --timing --binary -O3 -j $(VERILATOR_BUILD_JOBS) \
		-Wno-fatal -Wno-TIMESCALEMOD --top-module ss_vga_doubler_tb \
		--Mdir $(VGA_SIM)/obj_dir $(SS_ROOT)/hdl/ss_vga_doubler.sv $(ZED_ROOT)/hdl/zedboard_scanlines.sv \
		$(SS_ROOT)/hvl/ss_vga_doubler_tb.sv > $(VGA_SIM)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(VGA_SIM)/build.log; exit 1; }
	cd $(VGA_SIM) && ./obj_dir/Vss_vga_doubler_tb

PROBE_SIM := $(BUILD_DIR)/probe_sim
probe_sim:
	mkdir -p $(PROBE_SIM)
	$(VERILATOR) -sv --timing --binary -j $(VERILATOR_BUILD_JOBS) \
		-Wno-fatal -Wno-TIMESCALEMOD --top-module ss_hp0_probe_tb \
		--Mdir $(PROBE_SIM)/obj_dir $(DDR_MODEL) $(SS_ROOT)/hdl/ss_hp0_probe.sv \
		$(SS_ROOT)/hvl/ss_hp0_probe_tb.sv > $(PROBE_SIM)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(PROBE_SIM)/build.log; exit 1; }
	cd $(PROBE_SIM) && ./obj_dir/Vss_hp0_probe_tb

clean:
	rm -rf $(BUILD_DIR)

.PHONY: sd_card load read sim sim_check top_sim probe_sim vga_sim clean
