# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Z80 software harness (SDCC)
#------------------------------------------------------------------------------
SHELL := /bin/bash

SDCC      ?= sdcc
ASZ80     ?= sdasz80
MAKEBIN   ?= makebin
PYTHON    ?= python3

OUT_DIR   := out
SRC_DIR   := src
START_DIR := startup
TOOLS_DIR := tools

PROGRAM   ?= main
TARGET    := z80_$(PROGRAM)
PROGRAMS  := main os_monitor os_simple halt_test branch_load_store branch_flags branch_corner_cases alu_16bit stack_ops cb_rotates_shifts cb_bit_ops subroutines
IHX       := $(OUT_DIR)/$(TARGET).ihx
BIN       := $(OUT_DIR)/$(TARGET).bin
MAP       := $(OUT_DIR)/$(TARGET).map
MEMINIT   := $(OUT_DIR)/$(TARGET)_mem_init.svh

C_SRCS    := $(SRC_DIR)/$(PROGRAM).c
CRT0_SRC  := $(START_DIR)/crt0.s
CRT0_REL  := $(OUT_DIR)/crt0.rel

SDCC_FLAGS := -mz80 --no-std-crt0 --code-loc 0x0000 --data-loc 0xC000

.PHONY: help all all_images toolcheck clean

help:
	@echo "Targets:"
	@echo "  all        - Build IHX/BIN and generate memory-init include for PROGRAM=$(PROGRAM)"
	@echo "  all_images - Build memory-init images for all software programs"
	@echo "  toolcheck  - Check required host tools"
	@echo "  clean      - Remove generated outputs"

all: toolcheck $(MEMINIT)
	@echo "[sw] build complete: $(IHX) $(BIN) $(MEMINIT)"

all_images: toolcheck
	@set -e; \
	for p in $(PROGRAMS); do \
	  echo "[sw] building program $$p"; \
	  $(MAKE) PROGRAM=$$p all; \
	done

toolcheck:
	@command -v $(SDCC) >/dev/null || { echo "[sw] ERROR: sdcc not found"; exit 1; }
	@command -v $(ASZ80) >/dev/null || { echo "[sw] ERROR: sdasz80 not found"; exit 1; }
	@command -v $(MAKEBIN) >/dev/null || { echo "[sw] ERROR: makebin not found"; exit 1; }
	@command -v $(PYTHON) >/dev/null || { echo "[sw] ERROR: python3 not found"; exit 1; }

$(OUT_DIR):
	@mkdir -p $(OUT_DIR)

$(IHX): $(C_SRCS) | $(OUT_DIR)
	$(SDCC) $(SDCC_FLAGS) -o $(IHX) $(C_SRCS)

$(BIN): $(IHX)
	$(MAKEBIN) -s 65536 $(IHX) $(BIN)

$(MEMINIT): $(BIN) $(TOOLS_DIR)/bin_to_meminit.py
	$(PYTHON) $(TOOLS_DIR)/bin_to_meminit.py $(BIN) --base 0x0000 --output $(MEMINIT)

clean:
	rm -f $(OUT_DIR)/*.ihx $(OUT_DIR)/*.lk $(OUT_DIR)/*.lst $(OUT_DIR)/*.map
	rm -f $(OUT_DIR)/*.noi $(OUT_DIR)/*.rel $(OUT_DIR)/*.rst $(OUT_DIR)/*.sym
	rm -f $(OUT_DIR)/*.bin $(OUT_DIR)/*.svh
