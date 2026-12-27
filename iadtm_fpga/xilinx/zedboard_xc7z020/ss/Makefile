# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Saturn on the ZedBoard (Zynq-7000 XC7Z020; the PS only for its DDR), Vivado non-project
# flow. Saturn Gate 3 step 4 (iadtm_ip/units/consoles/ss/doc/SS_GATE3.md).
#
#   make bit                     synthesis, place and route (the flow's harder directives,
#                                XILINX_IMPL_EXPLORE), bitstream (timing must be met)
#   make program [SS_BIOS=<path>] ps7_init (the DDR), the BIOS (and WRAM-H) into the DDR,
#                                the bitstream, ps7_post_config: xsdb over J17 ("PROG")
#   make read                    the SH-2s' PCs, the status and the test's result words
#   SS_TEST=scu                  with program, read, sim: the test "BIOS" is
#                                sw/cpu/scu.S (Saturn Gate 4: the SCU's DMA, timers and
#                                DSP) instead of the dual test
#   SS_TEST=devregs              the device registers and VDP2's memories (sw/cpu/devregs.S);
#                                with program, then `make read SS_TEST=devregs`
#   SS_TEST=vdp2                 four VDP2 pictures (sw/cpu/vdp2.S) on the VGA port; with
#                                program, then `make read SS_TEST=vdp2` checks their CRCs
#   SS_TEST=vdp1                 four VDP1 pictures (sw/cpu/vdp1.S, Saturn Gate 6), likewise
#   SS_TEST=pad                  the two pads (sw/cpu/pad.S, Saturn Gate 9): a box for each
#                                button on the VGA port; `make read SS_TEST=pad` names those held;
#                                `make sim SS_TEST=pad` presses them on modelled USB controllers
#   SS_TEST=tone                 test tones (Saturn Gate 7 step 6): sw/cpu/snd_pcm.S starts the
#                                68000's sw/snd/snd_tone.s (a scale, A4 middle / right / left, a
#                                chord), round and round, on the codec's outputs; SW5 the volume
#   SS_TEST=scu_probe            the SCU probe (sw/scu_probe) in WRAM-H, started by
#                                sw/cpu/wramh_boot.S; sim decodes its log
#   make sim                     Verilator: ss_zed_core with a modelled DDR running the
#                                dual test (iadtm_ip/units/consoles/ss/sw/cpu/dual.S)
#   make sim_check               sim, then in the 352 mode, with DDR jitter, and the probe's
#                                and the VGA line doubler's benches (probe_sim, vga_sim)
#   make probe_bit | probe_program | probe_read [PROBE_RUNS=n]
#                                the HP0 latency probe (hdl/ss_hp0_zedboard.sv), whose
#                                numbers go into SS_DDR_RLAT, SS_DDR_RGAP and SS_DDR_WLAT;
#                                PROBE_HP=1 measures HP1, VDP1's port
#
# The core is iadtm_ip/units/consoles/ss. Without SS_BIOS the "BIOS" is the dual test
# (both SH-2s; its result words in WRAM-H, which `make read` shows), with SS_CACHE=1 its
# cache on. SS_BIOS is a raw BIOS image (512 KB, as dumped: big-endian): BIOS images are
# not stored here, and nothing in build/ is committed. Sound goes to the codec's line out and headphones (Gate 7 step 6; SW5 up: BTNU / BTND the volume); the pads are USB controllers in JC (Gate 9).
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
SS_ROOT    := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(SS_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
ZED_ROOT   := $(abspath $(SS_ROOT)/..)
BUILD_DIR  := $(SS_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
XSDB       ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT   ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
PART       := xc7z020clg484-1
HW_SERVER  ?= localhost:3121
DEFINES    := XILINX_VIVADO
PYTHON     ?= python3
SH_CROSS   ?= /NAS/tools/sh-elf/bin/sh-elf-

# The DDR as ss_zed_core lays it out
DDR_BASE   := 0x02000000
WRAMH_BASE := 0x02200000

# The core's file list (ALL_VERILOG_HDL_FILES), then the board's
include $(IP_ROOT)/units/consoles/ss/inc/ss_filelist.mk
SS_CORE    := $(IP_ROOT)/units/consoles/ss
CORE_SOURCES := $(call uniq,$(ALL_VERILOG_HDL_FILES)) $(SS_ROOT)/hdl/ss_vga_doubler.sv \
                $(SS_ROOT)/hdl/ss_zed_core.sv
INCLUDES     := $(call uniq,$(ALL_VERILOG_INCLUDE))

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
TOP        := ss_zedboard_top
RUN_DIR    := $(BUILD_DIR)/$(TOP)
BIT        := $(RUN_DIR)/$(TOP).bit
USB_PAD    := $(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
              $(ZED_ROOT)/hdl/zedboard_usb_pad.sv
AUDIO      := $(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
              $(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv $(ZED_ROOT)/hdl/zedboard_volume.sv
SOURCES    := $(CORE_SOURCES) $(USB_PAD) $(AUDIO) $(ZED_ROOT)/hdl/zedboard_scanlines.sv $(SS_ROOT)/hdl/ss_zedboard_ps7.sv $(SS_ROOT)/hdl/$(TOP).sv

bit:
	mkdir -p $(RUN_DIR)
	printf '%s\n' $(SOURCES) > $(RUN_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(RUN_DIR)/includes.f
	cd $(RUN_DIR) && XILINX_IMPL_BIT=1 XILINX_IMPL_EXPLORE=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(RUN_DIR)/sources.f $(RUN_DIR)/includes.f \
		$(SS_ROOT)/syn/ss_zedboard.xdc $(DEFINES)

program: $(IMAGE_DEPS)
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(IMAGES)

# BOOT.BIN for the board's own SD slot (J12), instead of make program at each power-up: the
# same bitstream and DDR files, loaded by the FSBL (../boot)
boot: $(IMAGE_DEPS)
	$(if $(strip $(SS_BIOS)),mkdir -p $(BUILD_DIR)/boot && cp "$(SS_BIOS)" $(BUILD_DIR)/boot/bios.bin)
	$(MAKE) --no-print-directory -C $(ZED_ROOT)/boot image BIT="$(BIT)" OUT=$(BUILD_DIR)/boot/BOOT.BIN \
		IMAGES="$(if $(strip $(SS_BIOS)),$(BUILD_DIR)/boot/bios.bin@$(DDR_BASE),$(IMAGES))"

read:
	$(XSDB) $(SS_ROOT)/sw/ss_read.tcl $(HW_SERVER) $(SS_TEST)

#----------------------------------------------------------------------------------------
# Simulation: ss_zed_core and the modelled DDR. The latencies are the HP0 probe's (in
# fabric clocks), measured on the board 2026-12-16 (README), as in the core's Makefile.
#----------------------------------------------------------------------------------------
SS_DDR_RLAT   ?= 14
SS_DDR_RGAP   ?= 1
SS_DDR_WLAT   ?= 8
SS_DDR_JITTER ?= 0
SIM_EXTRA     ?= $(if $(filter scu_probe,$(SS_TEST)),+TIMEOUT=2000000000,)
DDR_ARGS       = +DDR_RLAT=$(SS_DDR_RLAT) +DDR_RGAP=$(SS_DDR_RGAP) +DDR_WLAT=$(SS_DDR_WLAT)
SIM_DIR    := $(BUILD_DIR)/sim
SIM_BIN    := $(SIM_DIR)/obj_dir/Vss_zed_core_tb
DDR_MODEL  := $(SS_CORE)/hvl/ss_axi_ddr_model.sv $(SS_CORE)/hvl/ss_axi_hp_model.sv

$(SIM_BIN): $(CORE_SOURCES) $(DDR_MODEL) $(SS_ROOT)/hvl/ss_zed_core_tb.sv
	mkdir -p $(SIM_DIR)
	$(VERILATOR) -sv --timing --binary -O3 -j $(VERILATOR_BUILD_JOBS) \
		-Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		--top-module ss_zed_core_tb $(addprefix -I,$(INCLUDES)) \
		--Mdir $(SIM_DIR)/obj_dir $(DDR_MODEL) $(SS_ROOT)/hvl/ss_zed_core_tb.sv \
		$(CORE_SOURCES) > $(SIM_DIR)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(SIM_DIR)/build.log; exit 1; }

SIM_RUN = cd $(SIM_DIR) && ./obj_dir/Vss_zed_core_tb +BIOS=$(DUAL_BIN) +WRAMH=$(WRAMH_BIN) \
	+TEST=$(SS_TEST)

sim: $(SIM_BIN) $(DUAL_BIN) $(WRAMH_BIN)
	$(SIM_RUN) $(DDR_ARGS) +DDR_JITTER=$(SS_DDR_JITTER) $(SIM_EXTRA)
ifeq ($(SS_TEST),scu_probe)
	$(PYTHON) $(SS_CORE)/sw/scu_probe/scu_probe_log.py $(SIM_DIR)/scu_probe_ram.bin \
	    --check-dsp
endif

sim_check: sim probe_sim vga_sim
	$(SIM_RUN) $(DDR_ARGS) +DDR_JITTER=$(SS_DDR_JITTER) +CLK352=1
	$(SIM_RUN) $(DDR_ARGS) +DDR_JITTER=4 +verilator+seed+5

#----------------------------------------------------------------------------------------
# The HP0 latency probe: its own bitstream (hdl/ss_hp0_zedboard.sv), its bench
#----------------------------------------------------------------------------------------
PROBE_TOP  := ss_hp0_zedboard
PROBE_HP   ?= 0
PROBE_DIR  := $(BUILD_DIR)/$(PROBE_TOP)$(if $(filter 1,$(PROBE_HP)),_hp1)
PROBE_BIT  := $(PROBE_DIR)/$(PROBE_TOP).bit
PROBE_RUNS ?= 10
PROBE_SOURCES := $(SS_ROOT)/hdl/ss_hp0_probe.sv $(ZED_ROOT)/hdl/zedboard_ps7_hp0.sv \
	$(SS_ROOT)/hdl/ss_zedboard_ps7.sv $(SS_ROOT)/hdl/$(PROBE_TOP).sv

probe_bit:
	mkdir -p $(PROBE_DIR)
	printf '%s\n' $(PROBE_SOURCES) > $(PROBE_DIR)/sources.f
	: > $(PROBE_DIR)/includes.f
	cd $(PROBE_DIR) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(PROBE_TOP) $(PART) $(PROBE_DIR)/sources.f $(PROBE_DIR)/includes.f \
		$(SS_ROOT)/syn/$(PROBE_TOP).xdc $(DEFINES) $(if $(filter 1,$(PROBE_HP)),PROBE_HP1)

probe_program:
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(PROBE_BIT) $(PS7_INIT) $(HW_SERVER)

probe_read:
	$(XSDB) $(SS_ROOT)/sw/ss_hp0_probe.tcl $(HW_SERVER) $(PROBE_RUNS)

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

.PHONY: bit program boot read sim sim_check probe_bit probe_program probe_read probe_sim vga_sim clean
