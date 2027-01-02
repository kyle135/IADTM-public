# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# The ZedBoard's loader: files from the PC into the DDR over Ethernet (README.md)
#
#   make         build/ps7_net.elf, with the ARM GCC that Vivado brings
#   make check   on the PC: the loader's own code with made-up and damaged frames, under the address sanitizer
#   make qemu    the board's program in QEMU's Zynq with the PC tool and a bad cable. IMAGE=<file>, BITSTREAM=<file>: those too
#----------------------------------------------------------------------------------------
SHELL     := /bin/bash
HERE      := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
include $(HERE)/../../../../iadtm_ip/inc/tools.mk
.DEFAULT_GOAL := all
ARM_CROSS ?= $(patsubst %gcc,%,$(firstword $(wildcard $(XILINX_HOME)/Vivado/*/gnu/aarch32/lin/gcc-arm-none-eabi/bin/arm-none-eabi-gcc $(XILINX_HOME)/Vitis/*/gnu/aarch32/lin/gcc-arm-none-eabi/bin/arm-none-eabi-gcc) arm-none-eabi-gcc))
QEMU_ARM  ?= $(firstword $(wildcard /NAS/tools/arm-none-eabi/qemu-*/qemu-system-arm /NAS/tools/arm-none-eabi/qemu-*/usr/bin/qemu-system-arm) qemu-system-arm)
B         := $(HERE)/build
IMAGE     ?=
BITSTREAM ?=
START     := $(HERE)/../unpack/ps7_unpack_start.S
ARM_GCC    = $(ARM_CROSS)gcc -mcpu=cortex-a9 -marm -O3 -ffreestanding -fno-strict-aliasing -mno-unaligned-access -fno-tree-loop-distribute-patterns -nostdlib -Wall -Wextra -Werror \
             -Wl,--defsym=ps7_unpack=ps7_net -T $(HERE)/ps7_net.ld
.PHONY: all check qemu clean
all: $(B)/ps7_net.elf
# The unpacker's start-up code, which calls ps7_unpack: here that is ps7_net
$(B)/ps7_net.elf: $(START) $(HERE)/ps7_net.c $(HERE)/ps7_net.ld
	@mkdir -p $(B)
	@which $(ARM_CROSS)gcc > /dev/null || { echo "no ARM GCC: ARM_CROSS=<prefix>"; exit 1; }
	$(ARM_GCC) -o $@ $(filter %.S %.c,$^)
# For QEMU, whose Zynq has no configuration port: the same with a model of it
$(B)/ps7_net_model.elf: $(START) $(HERE)/ps7_net.c $(HERE)/ps7_net.ld $(HERE)/ps7_net_pl_model.h
	@mkdir -p $(B)
	$(ARM_GCC) -DPL_MODEL -o $@ $(filter %.S %.c,$^)
$(B)/host: $(HERE)/ps7_net.c $(HERE)/ps7_net_pl_model.h
	@mkdir -p $(B)
	gcc -O2 -fno-strict-aliasing -Wall -Wextra -Werror -fsanitize=address,undefined -fno-sanitize-recover -DHOST -o $@ $<
check: $(B)/host
	set -e; for s in 1 2 3 4; do ASAN_OPTIONS=detect_leaks=0 $(B)/host 1000 $$s & p="$$p $$!"; done; for i in $$p; do wait $$i; done
qemu: $(B)/ps7_net.elf $(B)/ps7_net_model.elf
	python3 $(HERE)/ps7_net_check.py $(QEMU_ARM) $(B)/ps7_net_model.elf '$(IMAGE)' '$(BITSTREAM)'
clean:
	rm -rf $(B)
