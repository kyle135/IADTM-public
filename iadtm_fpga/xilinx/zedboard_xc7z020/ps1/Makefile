# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# The PS1 on the ZedBoard (Zynq-7000 XC7Z020): CPU, GPU and SPU in the PL, with main RAM,
# BIOS and sound RAM in the PS DDR (S_AXI_HP0) and VRAM there too (S_AXI_HP1, FEAT-091).
# Vivado non-project flow.
#
#   make demo       the demo program (sw/ps1_zed_demo.S) as build/ps1_zed_demo.bin
#   make sim        Verilator: the whole top with a modelled DDR (random latency); one VGA
#                   frame to build/sim/frame.ppm (and .png), the SPU's samples to
#                   build/sim/audio.wav. SIM_ARGS adds plusargs, as +PAD1=010
#   make disc       the CD demo's disc: build/ps1_zed_cd.bin, .cue and .img (for an SD card)
#   make cd         the CD demo (sw/ps1_zed_cd.S) as build/ps1_zed_cd.bios.bin
#   make cd_sim     the whole top running it with the disc on a modelled SD card; the picture
#                   on the VGA pins and the samples to the codec must be the disc's
#   make cd_sd_sim  as cd_sim, but the CD demo comes from the card as the BIOS (FEAT-084):
#                   build/ps1_zed_cd_sd.img, the BIOS then the disc, and nothing preloaded
#   make sd_card    BIOS=<512 KB BIOS> [DISC=<disc .img>]: build/ps1_sd.img, the card image
#                   with the BIOS loaded at each reset and the disc after it (dd it raw to
#                   the card); without BIOS, the CD demo
#   make bit        synthesis, place and route, bitstream (timing must be met)
#   make program    ps7_init (the DDR), the demo into the DDR as the BIOS, the bitstream,
#                   over the J17 USB-JTAG port (xsdb, ../tcl/ps7_program.tcl)
#   make cd_program the same with the CD demo
#
# The console is iadtm_ip/units/consoles/ps1 (ps1 with EXT_MEM = 1 and EXT_VRAM = 1,
# ps1_ddr and ps1_vram_ddr); the PS7 wrapper with HP0 and HP1 is this build's own
# (hdl/ps1_zedboard_ps7.sv), the xsdb script the ZedBoard's shared one (../tcl).
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
DEMO_ROOT  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(DEMO_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
ZED_ROOT   := $(abspath $(DEMO_ROOT)/..)
BUILD_DIR  := $(DEMO_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
include $(IP_ROOT)/units/consoles/ps1/inc/ps1_filelist.mk
.DEFAULT_GOAL := bit

VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
XSDB       ?= $(XILINX_VIVADO_HOME)/bin/xsdb
PS7_INIT   ?= $(XILINX_VIVADO_HOME)/data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
PART       := xc7z020clg484-1
TOP        := ps1_zedboard_top
TB_TOP     := ps1_zedboard_tb
XDC        := $(DEMO_ROOT)/syn/ps1_zedboard.xdc
HW_SERVER  ?= localhost:3121
MIPS_CROSS ?= mips-linux-gnu-
BIOS_ADDR  := 0x01200000

PS1_DIR := $(IP_ROOT)/units/consoles/ps1
# The PS1 without the on-chip RAM and BIOS (EXT_MEM = 1 leaves them out)
PS1_SOURCES := $(filter-out %/ps1_ram.sv %/ps1_bios.sv,$(PS1_HDL_FILES))
SOURCES := \
	$(ALL_VERILOG_HDL_FILES) $(PS1_SOURCES) \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(ZED_ROOT)/hdl/zedboard_volume.sv \
	$(ZED_ROOT)/hdl/zedboard_scanlines.sv \
	$(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(ZED_ROOT)/hdl/zedboard_usb_pad.sv \
	$(ZED_ROOT)/tg16/hdl/tg16_sd_disc.sv \
	$(ZED_ROOT)/hdl/zedboard_sd_loader.sv \
	$(ZED_ROOT)/hdl/zedboard_ddr_writer.sv \
	$(DEMO_ROOT)/hdl/ps1_zedboard_clk.sv \
	$(DEMO_ROOT)/hdl/ps1_zedboard_ps7.sv \
	$(DEMO_ROOT)/hdl/ps1_zedboard_top.sv
# The bench: the PS7 replaced by the AXI memory model
SIM_SOURCES := $(filter-out %/ps1_zedboard_ps7.sv,$(SOURCES)) \
	$(PS1_DIR)/hvl/ps1_axi_mem_model.sv $(DEMO_ROOT)/hvl/ps1_zedboard_ps7_model.sv \
	$(ZED_ROOT)/tg16/hvl/tg16_sd_card_model.sv \
	$(DEMO_ROOT)/hvl/$(TB_TOP).sv
INCLUDES := $(ALL_VERILOG_INCLUDE)

BIT     := $(BUILD_DIR)/$(TOP)/$(TOP).bit
DEMO    := $(BUILD_DIR)/ps1_zed_demo
CD_DEMO := $(BUILD_DIR)/ps1_zed_cd.bios
DISC    := $(BUILD_DIR)/ps1_zed_cd
SIM_DIR := $(BUILD_DIR)/sim

.PHONY: demo cd disc sim btnc_sim sim_build cd_sim cd_sd_sim sd_card bit program boot cd_program bios_program perf_read game_disc clean

# The host's C preprocessor, then the cross assembler and linker (no MIPS gcc needed)
# $(1): the program's path without its ending, $(2): its source
define assemble
	mkdir -p $(BUILD_DIR)
	$${HOST_CPP_CC:-gcc} -E -P -x assembler-with-cpp -o $(1).s $(2)
	$(MIPS_CROSS)as -EL -march=r3000 -mfp32 -msoft-float -mabi=32 -o $(1).o $(1).s
	$(MIPS_CROSS)ld -EL -Ttext=0xBFC00000 -e _start --build-id=none -o $(1).elf $(1).o
	$(MIPS_CROSS)objcopy -O binary -j .text $(1).elf $(1).bin
	$(MIPS_CROSS)objdump -d $(1).elf > $(1).lst
	python3 -c 'import sys; d = open(sys.argv[1], "rb").read(); d += bytes(-len(d) % 8); \
		open(sys.argv[2], "w").write("".join("%016x\n" % int.from_bytes(d[i:i+8], "little") \
		for i in range(0, len(d), 8)))' $(1).bin $(1).hex
endef

demo:
	$(call assemble,$(DEMO),$(DEMO_ROOT)/sw/ps1_zed_demo.S)

cd:
	$(call assemble,$(CD_DEMO),$(DEMO_ROOT)/sw/ps1_zed_cd.S)

disc:
	mkdir -p $(BUILD_DIR)
	python3 $(DEMO_ROOT)/sw/ps1_zed_cd_disc.py make $(DISC)
	python3 $(PS1_DIR)/sw/tools/ps1_cd_image.py $(DISC).cue $(DISC).img --region A

sim_build:
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --binary --sv --timing -O2 -Wno-fatal -Wno-TIMESCALEMOD -j 8 \
		--top-module $(TB_TOP) --Mdir $(SIM_DIR)/obj_dir $(addprefix -I,$(INCLUDES)) \
		$(SIM_SOURCES) > $(SIM_DIR)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(SIM_DIR)/build.log; exit 1; }

sim: demo sim_build
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_HEX=$(DEMO).hex \
		+FRAME=frame.ppm +AUDIO=audio.txt $(SIM_ARGS) | tee sim.log
	@grep -q '^PASS' $(SIM_DIR)/sim.log
	python3 -c 'import sys, wave, struct; \
		s = [tuple(map(int, l.split())) for l in open(sys.argv[1])]; \
		w = wave.open(sys.argv[2], "wb"); w.setnchannels(2); w.setsampwidth(2); \
		w.setframerate(44081); w.writeframes(b"".join(struct.pack("<hh", *x) for x in s))' \
		$(SIM_DIR)/audio.txt $(SIM_DIR)/audio.wav
	-python3 -c 'from PIL import Image; Image.open("$(SIM_DIR)/frame.ppm").save("$(SIM_DIR)/frame.png")'

# The same demo with BTNC pressed in the middle of DDR bursts, which the PS does not reset.
# The model waits at most 8 clocks a handshake, not 12: at 12 the demo's longest SPU frame
# takes 767 of its 768 clocks (sim), and other random delays make it late (LD5)
btnc_sim: demo sim_build
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_HEX=$(DEMO).hex +BTNC +AXI_MAX_WAIT=8 +AXI_BEAT_WAIT=8 +MAX_CYCLES=12000000 \
		+FRAME=btnc_frame.ppm +AUDIO=btnc_audio.txt | tee btnc_sim.log
	@grep -q '^PASS' $(SIM_DIR)/btnc_sim.log

cd_sim: cd disc sim_build
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_HEX=$(CD_DEMO).hex \
		+SD_IMAGE=$(DISC).img +NOPADS +ANY_CLASSES +SAMPLES=52000 +MAX_CYCLES=60000000 \
		+FRAME=cd_frame.ppm +AUDIO=cd_audio.txt | tee cd_sim.log
	@grep -q '^PASS' $(SIM_DIR)/cd_sim.log
	-python3 -c 'from PIL import Image; Image.open("$(SIM_DIR)/cd_frame.ppm").save("$(SIM_DIR)/cd_frame.png")'
	python3 $(DEMO_ROOT)/sw/ps1_zed_cd_disc.py check $(SIM_DIR)/cd_frame.ppm $(SIM_DIR)/cd_audio.txt

# The CD demo as the BIOS from the card, the disc after it; the DDR starts with no BIOS, and
# the bench compares the BIOS the loader wrote with the demo before checking the disc's
# picture and tune as cd_sim does. BTNC is pressed in the middle of DDR bursts, the first
# one the loader's, so the card is read five times
cd_sd_sim: cd disc sim_build
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(BUILD_DIR)/ps1_zed_cd_sd.img PS1 \
		$(CD_DEMO).bin@$(BIOS_ADDR) --after $(DISC).img
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_CHECK=$(CD_DEMO).hex +SD_BIOS +BTNC \
		+SD_IMAGE=$(BUILD_DIR)/ps1_zed_cd_sd.img +NOPADS +ANY_CLASSES +SAMPLES=52000 +MAX_CYCLES=90000000 \
		+FRAME=cd_sd_frame.ppm +AUDIO=cd_sd_audio.txt | tee cd_sd_sim.log
	@grep -q '^PASS' $(SIM_DIR)/cd_sd_sim.log
	-python3 -c 'from PIL import Image; Image.open("$(SIM_DIR)/cd_sd_frame.ppm").save("$(SIM_DIR)/cd_sd_frame.png")'
	python3 $(DEMO_ROOT)/sw/ps1_zed_cd_disc.py check $(SIM_DIR)/cd_sd_frame.ppm $(SIM_DIR)/cd_sd_audio.txt

# The SD card for the board: the BIOS (the user's own, never committed; else the CD demo)
# loaded at each reset, then the disc (DISC=<image from ps1_cd_image.py>; else none)
sd_card: $(if $(BIOS),,cd)
	@test -z "$(BIOS)" || test -f "$(BIOS)" || { echo "BIOS=$(BIOS): no such file"; exit 1; }
	@test -z "$(DISC)" || test -f "$(DISC)" || { echo "DISC=$(DISC): no such file"; exit 1; }
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(BUILD_DIR)/ps1_sd.img PS1 \
		"$(if $(BIOS),$(BIOS),$(CD_DEMO).bin)"@$(BIOS_ADDR) $(if $(DISC),--after "$(DISC)")

bit:
	mkdir -p $(BUILD_DIR)/$(TOP)
	printf '%s\n' $(SOURCES) > $(BUILD_DIR)/sources.f
	printf '%s\n' $(INCLUDES) > $(BUILD_DIR)/includes.f
	cd $(BUILD_DIR)/$(TOP) && XILINX_IMPL_BIT=1 $(VIVADO) \
		-source $(IP_ROOT)/tools/run_xilinx_impl.tcl \
		-tclargs $(TOP) $(PART) $(BUILD_DIR)/sources.f $(BUILD_DIR)/includes.f $(XDC) XILINX_VIVADO

# ps7_init first (the PS1's memories are in the PS DDR), the demo written to the BIOS's
# place, then the bitstream, then ps7_post_config
program: demo
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(DEMO).bin@$(BIOS_ADDR)

cd_program: cd
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) $(CD_DEMO).bin@$(BIOS_ADDR)

# A real BIOS in the BIOS's place: BIOS=<the user's 512 KB image> (never committed)
bios_program:
	@test -n "$(BIOS)" && test -f "$(BIOS)" || { echo "BIOS=<a 512 KB BIOS image> needed"; exit 1; }
	$(XSDB) $(ZED_ROOT)/tcl/ps7_program.tcl $(BIT) $(PS7_INIT) $(HW_SERVER) "$(BIOS)"@$(BIOS_ADDR)

# BOOT.BIN for the board's own SD slot (J12), instead of make program at each power-up: the
# same bitstream and DDR files, loaded by the FSBL (../boot)
# The demo, or BIOS=<the user's 512 KB image>, is the BIOS until a card in JA brings one
boot: demo
	mkdir -p $(BUILD_DIR)/boot
	cp "$(or $(BIOS),$(DEMO).bin)" $(BUILD_DIR)/boot/bios.bin
	$(MAKE) --no-print-directory -C $(ZED_ROOT)/boot image BIT="$(BIT)" OUT=$(BUILD_DIR)/boot/BOOT.BIN \
		IMAGES=$(BUILD_DIR)/boot/bios.bin@$(BIOS_ADDR)

# The performance counters (FEAT-087) while the PS1 runs: WINDOWS windows of SECS seconds
SECS    ?= 1
WINDOWS ?= 1
perf_read:
	$(XSDB) $(DEMO_ROOT)/sw/ps1_perf.tcl $(HW_SERVER) $(SECS) $(WINDOWS)

# A game's disc image for the SD card: CHD=<game.chd> (or CUE=<game.cue>) to build/game.img
game_disc:
	mkdir -p $(BUILD_DIR)/game
	@test -n "$(CHD)$(CUE)" || { echo "CHD=<game.chd> or CUE=<game.cue> needed"; exit 1; }
	$(if $(CHD),chdman extractcd -f -i "$(CHD)" -o $(BUILD_DIR)/game/game.cue -ob $(BUILD_DIR)/game/game.bin)
	python3 $(PS1_DIR)/sw/tools/ps1_cd_image.py "$(if $(CHD),$(BUILD_DIR)/game/game.cue,$(CUE))" $(BUILD_DIR)/game.img
	rm -rf $(BUILD_DIR)/game

clean:
	rm -rf $(BUILD_DIR)
