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
ASSERT_TB_NAME := mips32_1_assert_tb
ASSERT_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(ASSERT_TB_NAME).sv
QUESTA_ASSERT_TB_FILE := $(call to_win,$(ASSERT_TB_FILE))
OS_SMOKE_TB_NAME := mips32_1_os_smoke_tb
OS_SMOKE_TB_FILE := $(MIPS32_1_HVL_DIRECTORY)/$(OS_SMOKE_TB_NAME).sv
OS_SMOKE_ROM ?= $(MIPS32_1_HVL_DIRECTORY)/rom/mips32_os_min.hex
VERILATOR_OUT_DIR := obj_dir
VERILATOR_BIN_OUT := $(VERILATOR_OUT_DIR)/V$(TB_NAME)
VERILATOR_OS_SMOKE_BIN := $(VERILATOR_OUT_DIR)/V$(OS_SMOKE_TB_NAME)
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

# Directed OS smoke without UVM dependencies.
verilator_os_smoke:
	@if [ -z "$(VERILATOR_BIN)" ]; then \
		echo "[verilator] ERROR: verilator not found in PATH" 1>&2; \
		exit 1; \
	fi
	@if [ "$(VERILATOR_HAS_BINARY)" != "1" ]; then \
		echo "[verilator] ERROR: this Verilator does not support --binary" 1>&2; \
		exit 1; \
	fi
	$(VERILATOR_BIN) --binary --sv --timing --top-module $(OS_SMOKE_TB_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(VERILATOR_INC_FLAGS) $(VERILOG_HDL_FILES) $(OS_SMOKE_TB_FILE)
	$(VERILATOR_OS_SMOKE_BIN) +HEX_FILE=$(OS_SMOKE_ROM)

# Focused lint target for CPU RTL only; avoids unrelated HVL package parsing.
verilator_core_lint:
	@if [ -z "$(VERILATOR_BIN)" ]; then \
		echo "[verilator] ERROR: verilator not found in PATH" 1>&2; \
		exit 1; \
	fi
	$(VERILATOR_BIN) --sv --lint-only --top-module $(TOP_NAME) -Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP $(VERILATOR_INC_FLAGS) $(VERILOG_HDL_FILES)

# Compile MIPS Code
compile_c_code:
	$(MAKE) -C sw all
	@echo "[mips32_1] sw/program.hex ready"

# Convenience target to just ensure hex exists
program.hex: compile_c_code
	@true

# Simulate
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

# Questa assertion smoke (no constrained-random / no covergroups / no UVM)
questa_assert_smoke: .questa.comp_sv.timestamp
	@if [ "$(QUESTA_AVAILABLE)" = "0" ]; then \
		echo "[questa] ERROR: QuestaSim not found. Set QUESTA_HOME to a valid install root." 1>&2; \
		exit 1; \
	fi
	$(VLOG) \
		-64 \
		-sv \
		-suppress 12110 \
		$(QUESTA_ASSERT_TB_FILE)
	set -o pipefail; \
	$(VSIM) \
		-work $(IP_NAME)_$(UNIT_NAME)_work \
		-c \
		-title "$(IP_NAME)_$(ASSERT_TB_NAME)" \
		-do "run -all; quit -f" \
		-voptargs=+acc \
		-t ns \
		$(ASSERT_TB_NAME) \
		| tee $(IP_NAME)_$(ASSERT_TB_NAME)_vsim.log

# Synthesize

.PHONY: clean compile_c_code program.hex xilinx_all questa_all questa_assert_smoke verilator_compile_for_simulation verilator_all verilator_os_smoke verilator_core_lint synthesize_design
