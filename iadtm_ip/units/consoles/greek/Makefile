# Author: Kyle D. Gilsdorf
#   make questa_all       The benches: the demo, the way to the DDR, and the recorded scene from DDR
#   make verilator_all    The same in Verilator
#   make scene            build/scene/scene.bin, the scene for the DDR, and the pictures to compare
#   make scene640         The same at 640 x 480 in build/scene640
#   make level1           Level 1, the hospital, at 640 x 480 in build/level1
#                         (all three with Python 3, NumPy and Pillow)
#   make sw               Builds sw/greek_demo.c and sw/greek_scene.c into their .hex again (needs
#                         sh-elf). The hex files are committed, so the benches need no toolchain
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
TOPS              := greek greek_ddr greek_scene
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(addprefix $(GREEK_DIRECTORY)/hvl/, greek_ddr_model.sv greek_tb.sv greek_ddr_tb.sv greek_scene_tb.sv)
C_INCLUDE         :=
C_FILES           :=

SH_CROSS ?= /NAS/tools/sh-elf/bin/sh-elf-
SH_FLAGS := -m2 -mb -O2 -Wall -Wextra -ffreestanding -fno-tree-loop-distribute-patterns -nostdlib \
            -Wl,-e,_start -Wl,--no-warn-rwx-segments
sw: sw/greek_demo.hex sw/greek_scene.hex
sw/greek_%.hex: sw/greek_%.c sw/greek_crt0.S sw/greek.h sw/greek.ld sw/greek_hex.py
	@mkdir -p build
	$(SH_CROSS)gcc $(SH_FLAGS) -T sw/greek.ld -o build/greek_$*.elf sw/greek_crt0.S sw/greek_$*.c -lgcc
	$(SH_CROSS)objcopy -O binary -j .text build/greek_$*.elf build/greek_$*.bin
	python3 sw/greek_hex.py build/greek_$*.bin $@

# The places that greek_scene_tb looks at. scene is 320 x 240, scene640 the same fight at 640 x 480
PLACES := 1916:2 2677:2 3303:2 4325:2
LEVEL1_PLACES := 300:2 1190:2 3650:2 5842:2 8526:2 11900:2 14000:2 17458:2 17810:2 18838:2 22201:2 22750:2 23262:2
scene: build/scene/scene.bin
scene640: build/scene640/scene.bin
level1: build/level1/scene.bin
build/scene/scene.bin: $(wildcard sw/art/*.py)
	HI=1 python3 sw/art/greek_scene_image.py build/scene $(PLACES)
build/scene640/scene.bin: $(wildcard sw/art/*.py)
	HI=2 python3 sw/art/greek_scene_image.py build/scene640 $(PLACES)
build/level1/scene.bin: $(wildcard sw/art/*.py)
	LEVEL=greek_hospital HI=2 python3 sw/art/greek_scene_image.py build/level1 $(LEVEL1_PLACES)
.verilator.simulate.timestamp .questa.simulate.timestamp .xilinx.simulate.timestamp: build/scene/scene.bin build/scene640/scene.bin build/level1/scene.bin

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
.PHONY: clean sw scene scene640 level1 fit verilator_all xilinx_all questa_all
