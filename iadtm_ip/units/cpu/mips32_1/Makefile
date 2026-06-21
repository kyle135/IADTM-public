#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
# Define System Variables
SHELL := /bin/bash
WHOAMI := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#------------------------------------------------------------------------------
# Design variables
IP_NAME := cpu
UNIT_NAME := mips32_1
TOP_NAME := mips32_1
# Heavy SV use (packages, typed/string params) — use the slang frontend
# for ORFS Yosys synthesis instead of the native read_verilog -sv reader.
ORFS_FRONTEND := slang

STA_CLOCK_PORT := i_clk
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(TOP_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS := $(sort $(MIPS32_1_TOPS))
C_INCLUDE := $(call uniq, $(ALL_C_INCLUDE))
C_FILES := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))
TB_NAME := mips32_1_tb
VERILATOR_OUT_DIR := obj_dir
VERILATOR_BIN_OUT := $(VERILATOR_OUT_DIR)/V$(TB_NAME)
VERILATOR_INC_FLAGS := $(addprefix -I,$(VERILOG_INCLUDE))
VERILATOR_BIN := $(shell command -v verilator 2>/dev/null)
VERILATOR_HAS_BINARY := $(shell [ -n "$(VERILATOR_BIN)" ] && $(VERILATOR_BIN) --help 2>&1 | grep -q -- --binary && echo 1 || echo 0)

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
# Clean
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f *.bin
	-rm -f *.hex
	-rm -f *.o
	-rm -f program
	-rm -rf $(VERILATOR_OUT_DIR)

verilator_compile_for_simulation:
	@if [ -z "$(VERILATOR_BIN)" ]; then \
		echo "[verilator] ERROR: verilator not found in PATH" 1>&2; \
		exit 1; \
	fi
	@if [ "$(VERILATOR_HAS_BINARY)" = "1" ]; then \
		$(VERILATOR_BIN) --binary --sv --timing --top-module $(TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(VERILATOR_INC_FLAGS) $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES); \
	else \
		echo "[verilator] INFO: this Verilator does not support --binary; running HDL lint-only compatibility mode"; \
		$(VERILATOR_BIN) --sv --lint-only --top-module $(TOP_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(VERILATOR_INC_FLAGS) $(VERILOG_HDL_FILES); \
	fi

verilator_all: verilator_compile_for_simulation
	@if [ "$(VERILATOR_HAS_BINARY)" = "1" ]; then \
		$(VERILATOR_BIN_OUT); \
	else \
		echo "[verilator] INFO: run skipped (no --binary support in this Verilator version)"; \
	fi

# Compile MIPS Code
compile_c_code:
	mips-linux-gnu-gcc \
		-g \
		-c \
		sw/program.S \
		-o program.o
	# Extract only .text (instructions) into a flat binary
	mips-linux-gnu-objcopy -j .text -O binary program.o program.bin
	# Emit 32-bit instruction words in hex, one per line
	hexdump -v -e '1/4 "%08x\n"' program.bin > sw/program.hex
	@echo "program.hex ready (raw machine code)"

# Convenience target to just ensure hex exists
program.hex: compile_c_code
	@true

# Simulate
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

# Synthesize

.PHONY: clean compile_c_code program.hex xilinx_all questa_all verilator_compile_for_simulation verilator_all synthesize_design
