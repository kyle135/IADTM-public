# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# A-E4GX firmware for mips32_1x1 (copied from the ML505 sw/ flow)
#
#   make boot           boot ROM image  -> boot_rom.hex (read by the bring-up
#                       project at synthesis: hdl/gx75_bringup_top.sv)
#   make app APP=hello  program-RAM image -> out/hello.bin (load it with
#                       sw/host/gx75_cpu.py load out/hello.bin)
#------------------------------------------------------------------------------
SHELL := /bin/bash

APP ?= hello

# The bare-metal mips-elf toolchain built under /NAS/tools (2026-12-16) is found on PATH
# or here when no mips*-linux-gnu gcc is installed.
MIPS_ELF_HOME ?= /NAS/tools/mips-elf
CROSS_PREFIX ?=
ifeq ($(strip $(CROSS_PREFIX)),)
CROSS_PREFIX := $(shell for p in mips-linux-gnu- mipsel-linux-gnu- mips64-linux-gnu- mips64el-linux-gnu- mips-elf- $(MIPS_ELF_HOME)/bin/mips-elf-; do command -v $${p}gcc >/dev/null 2>&1 && { echo $$p; break; }; done)
endif

CC       := $(CROSS_PREFIX)gcc
OBJCOPY  := $(CROSS_PREFIX)objcopy
OBJDUMP  := $(CROSS_PREFIX)objdump
PYTHON   := python3

# mips32_1 is little-endian and implements MIPS32 Release 1 only (no SEB/SEH/
# EXT/INS); nothing sets $gp. See the ML505 sw/Makefile for the history.
ARCHFLAGS := -EL -march=mips32 -mabi=32 -mno-abicalls -fno-pic -G0
CFLAGS    := $(ARCHFLAGS) -ffreestanding -fno-builtin -O2 -Wall -Wextra -Isrc
ASFLAGS   := $(ARCHFLAGS) -ffreestanding
LDCOMMON  := -nostdlib -Wl,--build-id=none -Wl,--orphan-handling=error

ROM_WORDS := 4096

.PHONY: all boot app smp ipi dbell toolcheck clean disasm

all: boot app smp ipi dbell

toolcheck:
	@CROSS_PREFIX="$(CROSS_PREFIX)" tools/check_toolchain.sh

out:
	@mkdir -p out

out/%.o: src/%.c src/gx75.h Makefile | out
	$(CC) $(CFLAGS) -c $< -o $@

out/crt0_%.o: startup/crt0_%.S Makefile | out
	$(CC) $(ASFLAGS) -c $< -o $@

boot: toolcheck boot_rom.hex

out/boot.elf: out/crt0_boot.o out/boot.o boot.ld
	$(CC) $(ASFLAGS) $(LDCOMMON) -Wl,-T,boot.ld -Wl,-Map,out/boot.map \
	    out/crt0_boot.o out/boot.o -o $@

boot_rom.hex: out/boot.elf tools/bin_to_word_hex.py
	$(OBJCOPY) -O binary $< out/boot.bin
	$(PYTHON) tools/bin_to_word_hex.py --endian little --pad-words $(ROM_WORDS) out/boot.bin $@
	@echo "[fw] boot ROM: $$(stat -c %s out/boot.bin) bytes -> $@"

app: toolcheck out/$(APP).bin

out/$(APP).elf: out/crt0_app.o out/$(APP).o app.ld
	$(CC) $(ASFLAGS) $(LDCOMMON) -Wl,-T,app.ld -Wl,-Map,out/$(APP).map \
	    out/crt0_app.o out/$(APP).o -o $@

out/$(APP).bin: out/$(APP).elf
	$(OBJCOPY) -O binary $< $@
	@echo "[fw] $(APP): $$(stat -c %s $@) bytes -> $@ (entry 0x80000000)"

# The two-core check as words for the board bench (hvl/gx75_board_tb.sv G5b), kept in
# git like boot_rom.hex so the bench needs no MIPS toolchain. Run it on the card with
# sw/host/gx75_cpu.py smp (which loads out/smp.bin).
smp: toolcheck
	$(MAKE) APP=smp out/smp.bin
	$(PYTHON) tools/bin_to_word_hex.py --endian little out/smp.bin smp.hex
	@echo "[fw] smp: $$(wc -l < smp.hex) words -> smp.hex"

# IPIs through the interrupt controller, the same way: ipi.hex for the board bench (G5c),
# sw/host/gx75_cpu.py ipi on the card.
ipi: toolcheck
	$(MAKE) APP=ipi out/ipi.bin
	$(PYTHON) tools/bin_to_word_hex.py --endian little out/ipi.bin ipi.hex
	@echo "[fw] ipi: $$(wc -l < ipi.hex) words -> ipi.hex"

# The host doorbell as an interrupt: dbell.hex for the board bench (G5d),
# sw/host/gx75_cpu.py dbell on the card.
dbell: toolcheck
	$(MAKE) APP=dbell out/dbell.bin
	$(PYTHON) tools/bin_to_word_hex.py --endian little out/dbell.bin dbell.hex
	@echo "[fw] dbell: $$(wc -l < dbell.hex) words -> dbell.hex"

disasm: out/boot.elf
	$(OBJDUMP) -d $<

clean:
	rm -rf out
