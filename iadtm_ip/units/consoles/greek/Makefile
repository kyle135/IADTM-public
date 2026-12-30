# Author: Kyle D. Gilsdorf
#   make questa_all       Runs the demo and checks every pixel of three pictures
#   make verilator_all    The same in Verilator
#   make sw               Builds sw/greek_demo.c into sw/greek_demo.hex again (needs sh-elf). The
#                         hex file is committed, so the benches need no toolchain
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
TOPS              := greek
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(GREEK_DIRECTORY)/hvl/greek_tb.sv
C_INCLUDE         :=
C_FILES           :=

SH_CROSS ?= /NAS/tools/sh-elf/bin/sh-elf-
SH_FLAGS := -m2 -mb -O2 -Wall -Wextra -ffreestanding -fno-tree-loop-distribute-patterns -nostdlib \
            -Wl,-e,_start -Wl,--no-warn-rwx-segments
sw: sw/greek_demo.hex
sw/greek_demo.hex: sw/greek_demo.c sw/greek_crt0.S sw/greek.h sw/greek.ld sw/greek_hex.py
	@mkdir -p build
	$(SH_CROSS)gcc $(SH_FLAGS) -T sw/greek.ld -o build/greek_demo.elf sw/greek_crt0.S sw/greek_demo.c -lgcc
	$(SH_CROSS)objcopy -O binary -j .text build/greek_demo.elf build/greek_demo.bin
	python3 sw/greek_hex.py build/greek_demo.bin $@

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
.PHONY: clean sw fit verilator_all xilinx_all questa_all
