# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# The PS1 on the QMTECH XC7K325T board: its programs, card images and whole-image benches.
# The bitstream is the board's: make -C .. bit IMAGE=ps1 (program, load, gpio likewise).
#
#   make demo       the demo program (sw/ps1_zed_demo.S) as build/ps1_zed_demo.bin
#   make sim        Verilator: the whole top on the memory port with the timed DDR3 model; one
#                   frame to build/sim/frame.ppm (and .png), the SPU's samples to
#                   build/sim/audio.wav. SIM_ARGS adds plusargs, as +PAD1=010
#   make disc       the CD demo's disc: build/ps1_zed_cd.bin, .cue and .img (for an SD card)
#   make cd         the CD demo (sw/ps1_zed_cd.S) as build/ps1_zed_cd.bios.bin
#   make cd_sim     the whole top running it with the disc on a modelled SD card; the picture
#                   that goes to DVI and the samples to the I2S must be the disc's
#   make cd_sd_sim  as cd_sim, but the CD demo comes from the card as the BIOS:
#                   build/ps1_zed_cd_sd.img, the BIOS then the disc, and nothing preloaded
#   make sd_card    BIOS=<512 KB BIOS> [DISC=<disc .img>]: build/ps1_sd.img, the card image
#                   with the BIOS loaded at each reset and the disc after it (dd it raw to
#                   the card); without BIOS, the CD demo
#   make perf_read  the performance counters of a running PS1, over JTAG
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
DEMO_ROOT  := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(DEMO_ROOT)/../../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip
BOARD_ROOT := $(abspath $(DEMO_ROOT)/..)
ZED_ROOT   := $(abspath $(BOARD_ROOT)/../zedboard_xc7z020)
BUILD_DIR  := $(DEMO_ROOT)/build

include $(IP_ROOT)/inc/tools.mk
include $(IP_ROOT)/units/consoles/ps1/inc/ps1_filelist.mk
.DEFAULT_GOAL := sim

XILINX_VIVADO_VERSIONS ?= 2026.1
VIVADO     := $(XILINX_VIVADO_HOME)/bin/vivado -mode batch -nojournal -notrace
TB_TOP     := ps1_qk7_tb
HW_SERVER  ?= localhost:3121
MIPS_CROSS ?= mips-linux-gnu-
BIOS_ADDR  := 0x01200000

PS1_DIR := $(IP_ROOT)/units/consoles/ps1
# The image's sources as the board's Makefile has them, the memory port replaced by its model
SOURCES := $(shell $(MAKE) -s --no-print-directory -C $(BOARD_ROOT) print_sources IMAGE=ps1)
SIM_SOURCES := $(filter-out %/qk7_ddr3_hp.sv %/qk7_jtag_mem.sv,$(SOURCES)) \
	$(BOARD_ROOT)/hvl/qk7_ui_model.sv $(DEMO_ROOT)/hvl/ps1_qk7_mem_model.sv \
	$(BOARD_ROOT)/tg16/hvl/tg16_sd_card_model.sv \
	$(DEMO_ROOT)/hvl/$(TB_TOP).sv
INCLUDES := $(ALL_VERILOG_INCLUDE)

DEMO    := $(BUILD_DIR)/ps1_zed_demo
CD_DEMO := $(BUILD_DIR)/ps1_zed_cd.bios
DISC    := $(BUILD_DIR)/ps1_zed_cd
SIM_DIR := $(BUILD_DIR)/sim

.PHONY: demo cd disc sim sw2_sim sim_build cd_sim cd_sd_sim sd_card perf_read game_disc clean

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
	$(VERILATOR) --binary --sv --timing -O2 -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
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

# The same demo with SW2 pressed in the middle of the memory port's bursts, which it does
# not reset
sw2_sim: demo sim_build
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_HEX=$(DEMO).hex +SW2 +MAX_CYCLES=12000000 \
		+FRAME=sw2_frame.ppm +AUDIO=sw2_audio.txt | tee sw2_sim.log
	@grep -q '^PASS' $(SIM_DIR)/sw2_sim.log

cd_sim: cd disc sim_build
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_HEX=$(CD_DEMO).hex \
		+SD_IMAGE=$(DISC).img +NOPADS +ANY_CLASSES +SAMPLES=52000 +MAX_CYCLES=60000000 \
		+FRAME=cd_frame.ppm +AUDIO=cd_audio.txt | tee cd_sim.log
	@grep -q '^PASS' $(SIM_DIR)/cd_sim.log
	-python3 -c 'from PIL import Image; Image.open("$(SIM_DIR)/cd_frame.ppm").save("$(SIM_DIR)/cd_frame.png")'
	python3 $(DEMO_ROOT)/sw/ps1_zed_cd_disc.py check $(SIM_DIR)/cd_frame.ppm $(SIM_DIR)/cd_audio.txt

# The CD demo as the BIOS from the card, the disc after it; the DDR starts with no BIOS, and
# the bench compares the BIOS the loader wrote with the demo before checking the disc's
# picture and tune as cd_sim does. SW2 is pressed in the middle of DDR bursts, the first
# one the loader's, so the card is read five times
cd_sd_sim: cd disc sim_build
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(BUILD_DIR)/ps1_zed_cd_sd.img PS1 \
		$(CD_DEMO).bin@$(BIOS_ADDR) --after $(DISC).img
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_CHECK=$(CD_DEMO).hex +SD_BIOS +SW2 \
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

# The performance counters (FEAT-087) while the PS1 runs: WINDOWS windows of SECS seconds
SECS    ?= 1
WINDOWS ?= 1
perf_read:
	mkdir -p $(BUILD_DIR)
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_perf.log -source $(DEMO_ROOT)/sw/ps1_perf.tcl -tclargs $(HW_SERVER) $(SECS) $(WINDOWS)

# A game's disc image for the SD card: CHD=<game.chd> (or CUE=<game.cue>) to build/game.img
game_disc:
	mkdir -p $(BUILD_DIR)/game
	@test -n "$(CHD)$(CUE)" || { echo "CHD=<game.chd> or CUE=<game.cue> needed"; exit 1; }
	$(if $(CHD),chdman extractcd -f -i "$(CHD)" -o $(BUILD_DIR)/game/game.cue -ob $(BUILD_DIR)/game/game.bin)
	python3 $(PS1_DIR)/sw/tools/ps1_cd_image.py "$(if $(CHD),$(BUILD_DIR)/game/game.cue,$(CUE))" $(BUILD_DIR)/game.img
	rm -rf $(BUILD_DIR)/game

clean:
	rm -rf $(BUILD_DIR)
