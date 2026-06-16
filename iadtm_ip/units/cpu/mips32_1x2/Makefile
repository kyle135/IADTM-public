SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := cpu
UNIT_NAME  := mips32_1x2
TOP_NAME   := mips32_1x2
# mips32_1x2 is the multi-core wrapper; it instantiates mips32_1 cores plus
# ahb_arbiter / ahb_decoder / boot_rom_ahb. mips32_1 itself synthesizes on
# the slang frontend (the native verilog frontend chokes on its newer SV
# constructs); reuse that here too.
ORFS_FRONTEND := slang
# Define SYNTHESIS so the `ifndef SYNTHESIS guard in boot_rom_ahb.sv suppresses
# $readmemh (unsupported by Yosys) during synthesis while simulation still works.
ORFS_SLANG_OPTS := -D SYNTHESIS
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
# $(sort) alphabetises and would put ahb_arbiter_hvl_pkg before ahb_hvl_pkg
# (and mips32_1_hvl_pkg before its program_counter/instruction_decoder/etc.
# child packages) — wrong order for VCS, which parses files left-to-right and
# rejects forward package references. $(call uniq, ...) dedups while keeping
# the dependency order built up by the included filelists.
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))
TB_NAME := mips32_1x2_tb
VERILATOR_OUT_DIR := obj_dir
VERILATOR_BIN_OUT := $(VERILATOR_OUT_DIR)/V$(TB_NAME)
VERILATOR_INC_FLAGS := $(addprefix -I,$(VERILOG_INCLUDE))
VERILATOR_BIN := $(shell command -v verilator 2>/dev/null)
VERILATOR_HAS_BINARY := $(shell [ -n "$(VERILATOR_BIN)" ] && $(VERILATOR_BIN) --help 2>&1 | grep -q -- --binary && echo 1 || echo 0)
clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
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
iverilog_all: .iverilog.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean iverilog_all xilinx_all questa_all verilator_compile_for_simulation verilator_all
