# Author: Kyle D. Gilsdorf
#   make questa_all       The benches: the demo, the way to the DDR, and the recorded scene from DDR
#   make verilator_all    The same in Verilator
#   make scene            build/scene/scene.bin, the scene for the DDR, and the pictures to compare
#   make scene640         The same at 640 x 480 in build/scene640
#   make level1           Level 1, the hospital, at 640 x 480 in build/level1
#                         (all three with Python 3, NumPy and Pillow)
#   make writes           What the player writes to the sample engine at those places, worked out on this PC
#   make sound            Level 1's sound as build/level1_sound.wav, as the sample engine plays it
#   make sw               Builds sw/greek_demo.c and sw/greek_scene.c into their .hex again (needs
#                         sh-elf). The hex files are committed, so the benches need no toolchain
#   make game             Charon (sw/charon), to be played: build/game/game.bin for the DDR (sh-elf, Python 3, NumPy, Pillow)
#   make measure          Charon as it measures how busy the engines are (sw/charon/charon_measure.h): build/measure/measure.bin for the DDR
#   make game_places      What greek_game_tb compares with, worked out on this PC
#   make game_soak        The game plays itself on this PC for a long time, also with a pad that is pressed at random
#   make pill             A pill that turns behind a figure (sw/pill): build/pill/pill.bin for the DDR; the same needs
#   make corridor         A corridor with textures, and the staff in it (sw/corridor): build/corridor/corridor.bin for the DDR
#   make salesman         The hero of Charon on show (sw/charon/salesman.c), from all sides: build/salesman/salesman.bin for the DDR
#   make ddrtest          Writes to the DDR without a pause and checks it, for loads that reset Greek in the middle (sw/ddrtest): build/ddrtest/ddrtest.bin
#   make budget           The scenes of the sprite engine's clock budget, which count their own clocks (sw/budget): build/budget/budget.bin for the DDR
#   make pill_places, make corridor_places, make salesman_places      What greek_pill_tb compares with, drawn by the engines' models on this PC
#   make fit              Greek alone in the ZedBoard's part at 100 MHz (Vivado 2024.2); build/fit/fit.log
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := consoles
UNIT_NAME  := greek
TOP_NAME   := greek
VERILATOR_USE_UVM := 0
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk
TOPS              := greek greek_bus greek_ddr greek_scene greek_game greek_pill greek_ddrtest
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(addprefix $(GREEK_DIRECTORY)/hvl/, greek_ddr_model.sv greek_tb.sv greek_bus_tb.sv greek_ddr_tb.sv greek_scene_tb.sv greek_game_tb.sv greek_pill_tb.sv greek_ddrtest_tb.sv)
C_INCLUDE         :=
C_FILES           :=

SH_CROSS ?= /NAS/tools/sh-elf/bin/sh-elf-
# Charon, make game and make measure, is built with SHAD and SHLD, the two instructions of the SH-3 that Greek's SH-2 has since CHANGELOG 9.79
# (the compiler's -m3 uses no others here). On an older bitstream it stops at the first: SHIFTS=0 builds one for that. All else here is
# for the SH-2 alone and runs on any
SHIFTS     ?= 1
CHARON_CPU := $(if $(filter 0,$(SHIFTS)),-m2,-m3)
SH_FLAGS := -m2 -mb -O2 -Wall -Wextra -ffreestanding -fno-tree-loop-distribute-patterns -nostdlib \
            -Wl,-e,_start -Wl,--no-warn-rwx-segments
sw: sw/greek_demo.hex sw/greek_scene.hex
sw/greek_%.hex: sw/greek_%.c sw/greek_crt0.S sw/greek.h sw/greek_sound.h sw/greek.ld sw/greek_hex.py
	@mkdir -p build
	$(SH_CROSS)gcc $(SH_FLAGS) -T sw/greek.ld -o build/greek_$*.elf sw/greek_crt0.S sw/greek_$*.c -lgcc
	$(SH_CROSS)objcopy -O binary -j .text build/greek_$*.elf build/greek_$*.bin
	python3 sw/greek_hex.py build/greek_$*.bin $@

game: build/game/game.bin
GAME_ART := $(filter-out sw/charon/art/charon_game_show.py sw/charon/art/charon_salesman_image.py, $(wildcard sw/charon/art/*.py sw/charon/art/*.c))
build/game/art.bin: $(GAME_ART) $(wildcard sw/charon/art/voice/*) $(wildcard sw/charon/art/pictures/*.png sw/charon/art/pictures/walkway/* sw/charon/art/pictures/river/* sw/charon/art/pictures/finds/* sw/charon/art/pictures/title/*) ../../graphics/triangle_engine/scripts/triangle_engine_scenes.py
	OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 python3 sw/charon/art/charon_game_image.py build/game
measure: build/measure/measure.bin
build/game/game.bin build/measure/measure.bin: build/game/art.bin build/pill/art.bin sw/greek_pill.h sw/charon/charon.c sw/charon/charon_ride.h sw/charon/charon_styx.h sw/charon/charon_waders.h sw/charon/charon_road.h sw/charon/charon_works.h sw/charon/charon_backdrop.h sw/charon/charon_city.h sw/charon/charon_dawn.h sw/charon/charon_walkway.h sw/charon/charon_ferry.h sw/charon/charon_lab.h sw/greek_game_crt0.S sw/greek_game.ld sw/greek.h sw/greek_sound.h sw/greek_game_bin.py
	@mkdir -p $(@D)
	$(SH_CROSS)gcc $(SH_FLAGS) $(CHARON_CPU) -ffunction-sections -fdata-sections -Wno-unused-function $(MEASURES) -Isw -Ibuild/game -Ibuild/pill -T sw/greek_game.ld -o build/greek_$(basename $(@F)).elf sw/greek_game_crt0.S sw/charon/charon.c -lgcc
	$(SH_CROSS)objcopy -O binary -j .text -j .fast build/greek_$(basename $(@F)).elf build/greek_$(basename $(@F)).bin
	python3 sw/greek_game_bin.py build/greek_$(basename $(@F)).bin build/game/art.bin $@
build/game/game.bin build/measure/measure.bin: build/charon_cpu
build/charon_cpu: FORCE                         # What the last one was built for: another choice builds it again
	@mkdir -p $(@D); echo "$(CHARON_CPU)" | cmp -s - $@ || echo "$(CHARON_CPU)" > $@
.PHONY: FORCE
build/measure/measure.bin: MEASURES := -DMEASURE
build/measure/measure.bin: sw/charon/charon_measure.h
GAME_HOST := build/greek_game_host
ENGINE_MODELS := $(filter-out %_main.cpp, $(wildcard $(addprefix $(IADTM_IP_DIRECTORY)/units/graphics/, triangle_engine/hvl/c_model/*.cpp sprite_engine/hvl/c_model/*.cpp)))
$(GAME_HOST): $(ENGINE_MODELS) sw/charon/charon_ride.h sw/charon/charon_styx.h sw/charon/charon_waders.h sw/charon/charon_road.h sw/charon/charon_works.h sw/charon/charon_backdrop.h sw/charon/charon_city.h sw/charon/charon_dawn.h sw/charon/charon_walkway.h sw/charon/charon_ferry.h sw/charon/charon_lab.h sw/greek_pill.h build/pill/art.bin
$(GAME_HOST): sw/charon/charon_host.c sw/charon/charon.c sw/greek.h sw/greek_sound.h build/game/art.bin
	gcc -O2 -g -Wall -Wextra -Wno-unused-function -Wno-pointer-to-int-cast -Wno-int-to-pointer-cast -fsanitize=undefined,bounds -fno-sanitize-recover=all -Isw -Ibuild/game -Ibuild/pill -c -o $@.o $<
	g++ -std=c++14 -O2 -fsanitize=undefined -o $@ $@.o $(ENGINE_MODELS)
# As in greek_game_tb: pictures played unseen : room, 256 times a gun, and 65536 for a ride in its lift : pad. Both engines' models draw them all: charon_game_show.py knows no smooth sprites
GAME_PLACES := 0:0:0 60:9:0 40:10:0 50:26:0 40:38:0 30:0:8028 70:1053:0 50:40:0 114:1034:0 60:42:0 90:2:0 60:65548:0 190:65538:0 250:65548:0 309:65548:0 0:65538:0 330:131073:0 700:0:0 8:524289:0 60:15:0 34:10:0 46:773:0 200:1048577:0 330:1048577:8080 640:1048577:0 90:2097152:1 330:4194304:0 108:8388609:0 80:536870922:0 100:16777216:0 260:83886080:0 200:150994944:0 200:1291845632:0 170:1291860992:0 130:1291846656:0 420:1048832:0 330:1069824:0 300:1089792:0 330:1091328:8080 130:318767104:1 115:318767104:5 170:285212672:9 120:822083584:1 50:0:8002 60:0:8100 110:-2147483648:0 240:-1946157056:0 250:-1979711488:0 245:-2113929216:0 240:-2046812416:0 70:-1912586496:0 130:-1811939328:1 120:13:0 100:134217728:0 420:134217728:0 60:285212672:c002 110:385875968:1 145:452984832:5 110:452984832:1 110:520093696:1 240:134217728:0 140:134217984:0 700:1048577:8008 20:1048577:0 420:1048832:8008 1450:1048832:8008
game_places: build/game/places.timestamp
build/game/places.timestamp: $(GAME_HOST) build/game/game.bin Makefile
	n=0; for p in $(GAME_PLACES); do echo $$n:$$p; n=$$((n + 1)); done | xargs -P 6 -I{} bash -c 'IFS=: read n u r k <<< {}; \
	    $(GAME_HOST) build/game/art.bin list build/game/list_$$n $$u $$r 0 4 $$k build/game/writes_$$n.txt || exit 255; \
	    $(GAME_HOST) build/game/art.bin rgb build/game/want_$$n.rgb $$u $$r 4 $$k || exit 255'
	touch $@
game_soak: $(GAME_HOST)
	$(GAME_HOST) build/game/art.bin rules
	$(GAME_HOST) build/game/art.bin behind
	$(GAME_HOST) build/game/art.bin city
	$(GAME_HOST) build/game/art.bin dawn
	$(GAME_HOST) build/game/art.bin styx2 12
	$(GAME_HOST) build/game/art.bin works 12
	for s in 0 1 2 3 4 5 6 7 "0 road" "1 road" "2 road" "3 road" "0 works" "1 works"; do $(GAME_HOST) build/game/art.bin soak 200000 $$s & p="$$p $$!"; done; for q in $$p; do wait $$q || exit 1; done

pill: build/pill/pill.bin
corridor: build/corridor/corridor.bin
salesman: build/salesman/salesman.bin
budget: build/budget/budget.bin
ddrtest: build/ddrtest/ddrtest.bin
build/ddrtest/art.bin:
	@mkdir -p $(@D)
	python3 -c 'import random, sys; sys.stdout.buffer.write(random.Random(1).randbytes(16384))' > $@
build/ddrtest/ddrtest.bin: sw/ddrtest/ddrtest.c build/ddrtest/art.bin
build/budget/art.bin: sw/budget/budget_scenes.py ../../graphics/sprite_engine/scripts/sprite_engine_budget.py
	python3 $< art $(@D)
build/budget/budget.bin: sw/budget/budget.c build/budget/art.bin
build/salesman/art.bin: sw/charon/art/charon_salesman_image.py sw/charon/art/charon_salesman.py sw/charon/art/charon_people.py sw/charon/art/charon_art.py
	python3 $< $(@D)
build/salesman/salesman.bin: sw/charon/salesman.c build/salesman/art.bin
build/pill/art.bin build/corridor/art.bin: $(GAME_ART)
	python3 sw/$(@D:build/%=%)/$(@D:build/%=%)_data.py $(@D)
build/pill/art.bin: sw/pill/pill_data.py
build/corridor/art.bin: sw/corridor/corridor_data.py
build/pill/pill.bin: sw/pill/pill.c sw/greek_pill.h build/pill/art.bin
build/corridor/corridor.bin: sw/corridor/corridor.c build/corridor/art.bin
build/pill/pill.bin build/corridor/corridor.bin build/salesman/salesman.bin build/budget/budget.bin build/ddrtest/ddrtest.bin: sw/greek_game_crt0.S sw/greek_game.ld sw/greek.h sw/greek_game_bin.py
	$(SH_CROSS)gcc $(SH_FLAGS) -Isw -I$(@D) -T sw/greek_game.ld -o build/greek_$(basename $(@F)).elf sw/greek_game_crt0.S $(filter %/$(basename $(@F)).c, $^) -lgcc
	$(SH_CROSS)objcopy -O binary -j .text -j .fast build/greek_$(basename $(@F)).elf build/greek_$(basename $(@F)).bin
	python3 sw/greek_game_bin.py build/greek_$(basename $(@F)).bin $(@D)/art.bin $@
build/greek_pill_host: sw/pill/pill.c sw/greek_pill.h build/pill/art.bin
build/greek_corridor_host: sw/corridor/corridor.c build/corridor/art.bin
build/greek_salesman_host: sw/charon/salesman.c build/salesman/art.bin
build/greek_pill_host build/greek_corridor_host build/greek_salesman_host: build/greek_%_host: sw/engines_host.c sw/greek.h $(ENGINE_MODELS)
	gcc -O2 -Wall -Wextra -Wno-unused-function -fsanitize=undefined -fno-sanitize-recover=all -DPROGRAM='"$*.c"' -Isw -Isw/$* -Isw/charon -Ibuild/$* -c -o $@.o $<
	g++ -std=c++14 -O2 -fsanitize=undefined -o $@ $@.o $(ENGINE_MODELS)
# As in greek_pill_tb: first picture : options of the program
PILL_PLACES     := 0:0 100:0 215:1 330:2 60:3 60:4 430:0 150:8
CORRIDOR_PLACES := 0:0 210:0 700:1 1100:2 460:3 900:4
SALESMAN_PLACES := 319:0 741:0 1660:0 47:769 60:907 30:612
pill_places: build/pill/places.timestamp
corridor_places: build/corridor/places.timestamp
salesman_places: build/salesman/places.timestamp
build/pill/places.timestamp: build/greek_pill_host build/pill/pill.bin
	n=0; for p in $(PILL_PLACES); do build/greek_pill_host build/pill/art.bin build/pill/want_$$n.rgb $${p%:*} $${p#*:} 3 || exit 1; n=$$((n + 1)); done
	touch $@
build/corridor/places.timestamp: build/greek_corridor_host build/corridor/corridor.bin
	n=0; for p in $(CORRIDOR_PLACES); do build/greek_corridor_host build/corridor/art.bin build/corridor/want_$$n.rgb $${p%:*} $${p#*:} 3 || exit 1; n=$$((n + 1)); done
	touch $@
build/salesman/places.timestamp: build/greek_salesman_host build/salesman/salesman.bin
	n=0; for p in $(SALESMAN_PLACES); do build/greek_salesman_host build/salesman/art.bin build/salesman/want_$$n.rgb $${p%:*} $${p#*:} 3 & q="$$q $$!"; n=$$((n + 1)); done; for p in $$q; do wait $$p || exit 1; done
	touch $@

# The places that greek_scene_tb looks at. scene is 320 x 240, scene640 the same fight at 640 x 480
PLACES := 1916:2 2677:2 3303:2 4325:2
LEVEL1_PLACES := 300:2 1970:2 2896:2 4250:2 4960:2 7700:2 9166:2 11300:2 11900:2 13800:2 16700:2 20600:2 22700:2 23135:2 25100:2 29300:2 31799:2 33060:2 33350:2 33739:2
scene: build/scene/scene.bin
scene640: build/scene640/scene.bin
level1: build/level1/scene.bin
build/scene/scene.bin: $(wildcard sw/charon/art/*.py)
	HI=1 python3 sw/charon/art/charon_scene_image.py build/scene $(PLACES)
build/scene640/scene.bin: $(wildcard sw/charon/art/*.py)
	HI=2 python3 sw/charon/art/charon_scene_image.py build/scene640 $(PLACES)
build/level1/scene.bin: $(wildcard sw/charon/art/*.py)
	LEVEL=charon_hospital HI=2 python3 sw/charon/art/charon_scene_image.py build/level1 $(LEVEL1_PLACES)
HOST := build/greek_sound_host
$(HOST): sw/charon/charon_sound_host.c sw/greek_sound.h
	@mkdir -p build
	gcc -O2 -Wall -Wextra -Isw -o $@ $<
writes: build/writes.timestamp
build/writes.timestamp: $(HOST) build/scene/scene.bin build/scene640/scene.bin build/level1/scene.bin
	for p in $(PLACES:%:2=%); do for s in scene scene640; do $(HOST) build/$$s/scene.bin writes build/$$s/writes_$$p.txt $$p 8 || exit 1; done; done
	for p in $(LEVEL1_PLACES:%:2=%); do $(HOST) build/level1/scene.bin writes build/level1/writes_$$p.txt $$p 8 || exit 1; done
	touch $@
sound: $(HOST) build/level1/scene.bin
	$(HOST) build/level1/scene.bin wav build/level1_sound.wav
.verilator.simulate.timestamp .questa.simulate.timestamp .xilinx.simulate.timestamp: build/writes.timestamp build/game/places.timestamp build/pill/places.timestamp build/corridor/places.timestamp build/salesman/places.timestamp build/ddrtest/ddrtest.bin

VIVADO ?= /NAS/tools/xilinx/Vivado/2024.2/Vivado/2024.2/bin/vivado
fit: sw/greek_demo.hex
	@mkdir -p build/fit
	cd build/fit && GREEK_FILES="$(VERILOG_HDL_FILES)" GREEK_INCLUDE="$(VERILOG_INCLUDE)" \
		GREEK_HEX="$(GREEK_DIRECTORY)/sw/greek_demo.hex" \
		$(VIVADO) -mode batch -nojournal -log fit.log -source $(GREEK_DIRECTORY)/syn/greek_fit.tcl > /dev/null
	@grep -E '^RESULT' build/fit/fit.log

clean:
	-rm -rf obj_dir_* build xsim.dir
	-rm -f *.vcd *.jou *.log *.pb *.wdb *.timestamp .*.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all:    .xilinx.simulate.timestamp
questa_all:    .questa.simulate.timestamp
.PHONY: clean ddrtest measure sw scene scene640 level1 writes sound pill pill_places corridor corridor_places fit verilator_all xilinx_all questa_all
