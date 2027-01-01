# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# The unpacker for what goes into the ZedBoard's DDR over JTAG (README.md). The boards' Makefiles make it when they need it.
#
#   make         build/ps7_unpack.elf, with the ARM GCC that Vivado brings
#   make check   on the PC: packed, compared, and damaged in 200 places
#   make qemu    the same program as on the board, in QEMU's Zynq. IMAGE=<file> for another than the test's own
#----------------------------------------------------------------------------------------
SHELL     := /bin/bash
HERE      := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
include $(HERE)/../../../../iadtm_ip/inc/tools.mk
.DEFAULT_GOAL := all
# In whichever Vivado or Vitis has it, or in the PATH
ARM_CROSS ?= $(patsubst %gcc,%,$(firstword $(wildcard $(XILINX_HOME)/Vivado/*/gnu/aarch32/lin/gcc-arm-none-eabi/bin/arm-none-eabi-gcc $(XILINX_HOME)/Vitis/*/gnu/aarch32/lin/gcc-arm-none-eabi/bin/arm-none-eabi-gcc) arm-none-eabi-gcc))
QEMU_ARM  ?= $(firstword $(wildcard /NAS/tools/arm-none-eabi/qemu-10.2.1/usr/bin/qemu-system-arm) qemu-system-arm)
B         := $(HERE)/build
IMAGE     ?= $(B)/test.bin
.PHONY: all check qemu clean
all: $(B)/ps7_unpack.elf
$(B)/ps7_unpack.elf: $(HERE)/ps7_unpack_start.S $(HERE)/ps7_unpack.c $(HERE)/ps7_unpack.ld
	@mkdir -p $(B)
	@which $(ARM_CROSS)gcc > /dev/null || { echo "no ARM GCC: ARM_CROSS=<prefix>, or PACK=0 to load without packing"; exit 1; }
	$(ARM_CROSS)gcc -mcpu=cortex-a9 -marm -O3 -ffreestanding -fno-tree-loop-distribute-patterns -nostdlib -Wall -Wextra -Werror -T $(HERE)/ps7_unpack.ld -o $@ $(filter %.S %.c,$^)
$(B)/test.bin: $(HERE)/ps7_unpack_check.py
	@mkdir -p $(B)
	python3 $(HERE)/ps7_unpack_check.py image $@
$(B)/host: $(HERE)/ps7_unpack.c
	@mkdir -p $(B)
	gcc -O2 -Wall -Wextra -Werror -fsanitize=address,undefined -DHOST -o $@ $<
check: $(B)/host $(B)/test.bin
	python3 $(HERE)/ps7_pack.py $(B)/test.packed $(B)/test.bin@0x10000000
	python3 $(HERE)/ps7_pack.py --check $(B)/test.packed $(B)/test.bin@0x10000000
	ASAN_OPTIONS=detect_leaks=0 python3 $(HERE)/ps7_unpack_check.py host $(B)/host $(B)/test.packed
qemu: $(B)/ps7_unpack.elf $(IMAGE)
	python3 $(HERE)/ps7_pack.py $(B)/qemu.packed $(IMAGE)@0x10000000
	python3 $(HERE)/ps7_unpack_check.py $(QEMU_ARM) $(B)/ps7_unpack.elf $(B)/qemu.packed $(IMAGE)@0x10000000
clean:
	rm -rf $(B)
