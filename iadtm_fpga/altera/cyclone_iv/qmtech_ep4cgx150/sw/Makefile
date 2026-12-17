# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# mips32_1 software harness (MIPS cross-compiler)
#------------------------------------------------------------------------------
SHELL := /bin/bash

OUT_DIR    := out
SRC_DIR    := src
START_DIR  := startup
TOOLS_DIR  := tools

PROGRAM    ?= main
SRC_C      := $(SRC_DIR)/$(PROGRAM).c
STARTUP    := $(START_DIR)/crt0.S
LDSCRIPT   := linker.ld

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
READELF  := $(CROSS_PREFIX)readelf
PYTHON   := python3

# mips32_1 is little-endian (data_memory byte lanes), so build -EL with any prefix.
# The image runs from the boot ROM with nothing setting $gp: no PIC/abicalls, no
# gp-relative small data. See linker.ld for the memory layout.
# -march=mips32 (Release 1): the core does not implement the Release 2 SPECIAL3
# instructions (SEB, SEH, EXT, INS, WSBH) and traps them as Reserved Instruction;
# with mips32r2, a (char) cast in main.c became SEB and the echo loop trapped.
ARCHFLAGS := -EL -march=mips32 -mabi=32 -mno-abicalls -fno-pic -G0
CFLAGS   := $(ARCHFLAGS) -ffreestanding -fno-builtin -O2 -Wall -Wextra
ASFLAGS  := $(ARCHFLAGS) -ffreestanding
LDFLAGS  := -nostdlib -Wl,-T,$(LDSCRIPT) -Wl,-Map,$(OUT_DIR)/$(PROGRAM).map \
            -Wl,--build-id=none -Wl,--orphan-handling=error

ELF      := $(OUT_DIR)/$(PROGRAM).elf
BIN      := $(OUT_DIR)/$(PROGRAM).bin
HEX      := $(OUT_DIR)/$(PROGRAM).hex
ROOT_HEX := program.hex

.PHONY: help all toolcheck install_toolchain clean disasm

help:
	@echo "Targets:"
	@echo "  all              - Build $(ELF), $(BIN), and $(HEX), then copy to $(ROOT_HEX)"
	@echo "  toolcheck        - Validate compiler-chain availability"
	@echo "  install_toolchain- Print install instructions (pass RUN=1 to execute on apt systems)"
	@echo "  disasm           - Dump disassembly for $(ELF)"
	@echo "  clean            - Remove generated software artifacts"
	@echo ""
	@echo "Variables:"
	@echo "  PROGRAM=<name>       (default: main, source: src/<name>.c)"
	@echo "  CROSS_PREFIX=<triplet-prefix> (ex: mips-linux-gnu-)"

all: toolcheck $(HEX)
	@cp -f $(HEX) $(ROOT_HEX)
	@echo "[sw] build complete: $(ELF) $(BIN) $(HEX)"
	@echo "[sw] compatibility copy: $(ROOT_HEX)"

install_toolchain:
	@if [[ "$(RUN)" == "1" ]]; then \
		$(TOOLS_DIR)/install_toolchain.sh --run; \
	else \
		$(TOOLS_DIR)/install_toolchain.sh; \
	fi

toolcheck:
	@CROSS_PREFIX="$(CROSS_PREFIX)" $(TOOLS_DIR)/check_toolchain.sh
	@[[ -f "$(SRC_C)" ]] || { echo "[sw] ERROR: missing source $(SRC_C)"; exit 1; }

$(OUT_DIR):
	@mkdir -p $(OUT_DIR)

$(OUT_DIR)/crt0.o: $(STARTUP) Makefile | $(OUT_DIR)
	$(CC) $(ASFLAGS) -c $< -o $@

$(OUT_DIR)/$(PROGRAM).o: $(SRC_C) Makefile | $(OUT_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(ELF): $(OUT_DIR)/crt0.o $(OUT_DIR)/$(PROGRAM).o $(LDSCRIPT)
	$(CC) $(ASFLAGS) $(LDFLAGS) $(OUT_DIR)/crt0.o $(OUT_DIR)/$(PROGRAM).o -o $@

$(BIN): $(ELF)
	$(OBJCOPY) -O binary $< $@

$(HEX): $(BIN) $(TOOLS_DIR)/bin_to_word_hex.py
	$(PYTHON) $(TOOLS_DIR)/bin_to_word_hex.py --endian little $(BIN) $@

disasm: $(ELF)
	$(OBJDUMP) -d $(ELF) | sed -n '1,200p'

clean:
	rm -rf $(OUT_DIR)
	rm -f $(ROOT_HEX)
