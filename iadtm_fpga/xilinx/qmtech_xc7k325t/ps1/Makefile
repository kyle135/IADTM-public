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
#   make card_sim   the SD card's three users (ps1_qk7_card) with a memory card, alone
#   make save_sim   the whole top: a program's saves to the memory card, over three starts
#   make sd_card    BIOS=<512 KB BIOS> [DISC=<disc .img>] [SAVE=<memory card>]:
#                   build/ps1_sd.img, the card image with the BIOS and the memory card loaded
#                   at each reset and the disc after them (dd it raw to the card); without
#                   BIOS, the CD demo; without SAVE, a new memory card; SAVE=none: none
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
CD_DISC := $(BUILD_DIR)/ps1_zed_cd
SIM_DIR := $(BUILD_DIR)/sim

.PHONY: demo cd disc sim sw2_sim sim_build cd_sim cd_sd_sim card_sim save_sim sd_card perf_read game_disc clean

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
	python3 $(DEMO_ROOT)/sw/ps1_zed_cd_disc.py make $(CD_DISC)
	python3 $(PS1_DIR)/sw/tools/ps1_cd_image.py $(CD_DISC).cue $(CD_DISC).img --region A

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
		+SD_IMAGE=$(CD_DISC).img +NOPADS +ANY_CLASSES +SAMPLES=52000 +MAX_CYCLES=60000000 \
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
		$(CD_DEMO).bin@$(BIOS_ADDR) --after $(CD_DISC).img
	set -o pipefail; cd $(SIM_DIR) && ./obj_dir/V$(TB_TOP) +BIOS_CHECK=$(CD_DEMO).hex +SD_BIOS +SW2 \
		+SD_IMAGE=$(BUILD_DIR)/ps1_zed_cd_sd.img +NOPADS +ANY_CLASSES +SAMPLES=52000 +MAX_CYCLES=90000000 \
		+FRAME=cd_sd_frame.ppm +AUDIO=cd_sd_audio.txt | tee cd_sd_sim.log
	@grep -q '^PASS' $(SIM_DIR)/cd_sd_sim.log
	-python3 -c 'from PIL import Image; Image.open("$(SIM_DIR)/cd_sd_frame.ppm").save("$(SIM_DIR)/cd_sd_frame.png")'
	python3 $(DEMO_ROOT)/sw/ps1_zed_cd_disc.py check $(SIM_DIR)/cd_sd_frame.ppm $(SIM_DIR)/cd_sd_audio.txt

# The memory card (FEAT-040): 128 KB, on the SD card before the disc. SAVE=<file> gives one read
# back from an SD card, or an emulator's .mcr; else it is new; SAVE=none leaves it out
SAVE       ?=
SAVE_ADR   := 0x02000000
SAVE_BLANK := $(BUILD_DIR)/memcard_blank.mcr
SAVE_FILE  := $(if $(filter none,$(SAVE)),,$(if $(SAVE),$(SAVE),$(SAVE_BLANK)))
$(SAVE_BLANK): $(PS1_DIR)/sw/tools/ps1_memcard.py
	mkdir -p $(BUILD_DIR)
	rm -f $@
	python3 $< format $@

# The SD card's users with a memory card, alone: an SDHC and an SDSC card, and an image without
# a memory card's file, at once
CARD_SIM     := $(BUILD_DIR)/card_sim
CARD_SOURCES := $(addprefix $(DEMO_ROOT)/hdl/, ps1_qk7_save.sv ps1_qk7_card.sv) $(PS1_DIR)/hdl/ps1_memory_card.sv \
	$(BOARD_ROOT)/tg16/hdl/tg16_sd_disc.sv $(addprefix $(ZED_ROOT)/hdl/, zedboard_sd_loader.sv zedboard_sd_saver.sv) \
	$(ZED_ROOT)/hvl/zedboard_sd_card_model.sv $(DEMO_ROOT)/hvl/ps1_qk7_card_tb.sv
card_sim:
	mkdir -p $(CARD_SIM)
	head -c 20000 /dev/urandom > $(CARD_SIM)/file.bin
	head -c 131072 /dev/urandom > $(CARD_SIM)/save.bin
	head -c 520000 /dev/urandom > $(CARD_SIM)/disc.bin
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(CARD_SIM)/card.img PS1 $(CARD_SIM)/file.bin@$(BIOS_ADDR) \
		$(CARD_SIM)/save.bin@$(SAVE_ADR) --after $(CARD_SIM)/disc.bin
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(CARD_SIM)/nofile.img PS1 $(CARD_SIM)/file.bin@$(BIOS_ADDR) \
		--after $(CARD_SIM)/disc.bin
	$(VERILATOR) --binary --sv --timing -O3 -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
		--top-module ps1_qk7_card_tb --Mdir $(CARD_SIM)/obj_dir $(CARD_SOURCES) > $(CARD_SIM)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(CARD_SIM)/build.log; exit 1; }
	@cd $(CARD_SIM); rm -f hc.log v1.log nofile.log; for v in hc v1; do \
		./obj_dir/Vps1_qk7_card_tb +SD=card.img +DISC=297 +sd_$$v > $$v.log 2>&1 & done; \
		./obj_dir/Vps1_qk7_card_tb +SD=nofile.img +DISC=41 +NOFILE > nofile.log 2>&1 & wait; \
		grep -hE '^(PASS|FAIL|a disc)' hc.log v1.log nofile.log; \
		grep -q '^PASS' hc.log && grep -q '^PASS' v1.log && grep -q '^PASS' nofile.log

# The whole image: sw/ps1_card_test.S counts its starts on the memory card, across SW2
SAVE_SIM  := $(BUILD_DIR)/save_sim
CARD_TEST := $(BUILD_DIR)/ps1_card_test
save_sim: $(SAVE_BLANK)
	$(call assemble,$(CARD_TEST),$(DEMO_ROOT)/sw/ps1_card_test.S)
	mkdir -p $(SAVE_SIM)
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(SAVE_SIM)/save.img PS1 $(CARD_TEST).bin@$(BIOS_ADDR) \
		$(SAVE_BLANK)@$(SAVE_ADR)
	$(VERILATOR) --binary --sv --timing -O2 -Wno-fatal -Wno-TIMESCALEMOD -j $(VERILATOR_BUILD_JOBS) \
		--top-module ps1_qk7_save_tb --Mdir $(SAVE_SIM)/obj_dir $(addprefix -I,$(INCLUDES)) \
		$(filter-out %/tg16_sd_card_model.sv %/$(TB_TOP).sv,$(SIM_SOURCES)) \
		$(ZED_ROOT)/hvl/zedboard_sd_card_model.sv $(DEMO_ROOT)/hvl/ps1_qk7_save_tb.sv > $(SAVE_SIM)/build.log 2>&1 \
		|| { grep -m10 -E '%Error' $(SAVE_SIM)/build.log; exit 1; }
	set -o pipefail; cd $(SAVE_SIM) && ./obj_dir/Vps1_qk7_save_tb +SD=save.img | tee save_sim.log
	@grep -q '^PASS' $(SAVE_SIM)/save_sim.log

# The SD card for the board: the BIOS (the user's own, never committed; else the CD demo) and
# the memory card, loaded at each reset, then the disc (DISC=<image from ps1_cd_image.py>;
# else none)
sd_card: $(if $(BIOS),,cd) $(filter $(SAVE_BLANK),$(SAVE_FILE))
	@test -z "$(BIOS)" || test -f "$(BIOS)" || { echo "BIOS=$(BIOS): no such file"; exit 1; }
	@test -z "$(DISC)" || test -f "$(DISC)" || { echo "DISC=$(DISC): no such file"; exit 1; }
	@test -z "$(SAVE_FILE)" || test "$$(stat -c %s "$(SAVE_FILE)")" = 131072 || { echo "$(SAVE_FILE): not a file of 131072 bytes"; exit 1; }
	python3 $(ZED_ROOT)/sw/zedboard_sd_image.py $(BUILD_DIR)/ps1_sd.img PS1 \
		"$(if $(BIOS),$(BIOS),$(CD_DEMO).bin)"@$(BIOS_ADDR) $(if $(SAVE_FILE),"$(SAVE_FILE)"@$(SAVE_ADR)) \
		$(if $(DISC),--after "$(DISC)")
	@[ -z "$(SAVE_FILE)" ] || { n=$$(( ($$(stat -c %s "$(if $(BIOS),$(BIOS),$(CD_DEMO).bin)") + 511) / 512 + 1 )); \
		echo "The memory card: 256 blocks from block $$n. Off the SD card, before writing another image to it:"; \
		echo "  sudo dd if=/dev/sdX of=memcard.mcr bs=512 skip=$$n count=256"; }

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
