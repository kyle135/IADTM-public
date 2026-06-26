#------------------------------------------------------------------------------
# MOS 6502 local build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY  := $(dir $(CURRENT_MAKEFILE))

TOP_NAME      := mos_6502
TB_NAME       := mos_6502_tb
ORFS_ROOT     ?= /NAS/tools/openroad
ORFS_PLATFORM ?= sky130hd
ORFS_FRONTEND ?= slang

ORFS_PLATFORM_DIR := $(ORFS_ROOT)/flow/platforms/$(ORFS_PLATFORM)
ORFS_LIBERTY      := $(firstword \
                     $(wildcard $(ORFS_PLATFORM_DIR)/lib/*tt_*.lib) \
                     $(wildcard $(ORFS_PLATFORM_DIR)/lib/*typical*.lib) \
                     $(wildcard $(ORFS_PLATFORM_DIR)/lib/*.lib))
YOSYS_BIN         := $(ORFS_ROOT)/tools/install/yosys/bin/yosys
OPENSTA_BIN       := $(ORFS_ROOT)/tools/install/OpenROAD/bin/sta

include $(abspath $(MAKEFILE_DIRECTORY)/inc/mos_6502_filelist.mk)

VERILOG_HDL_FILES := $(ALL_VERILOG_HDL_FILES)
VERILOG_HVL_FILES := $(ALL_VERILOG_HVL_FILES)
VERILOG_INCLUDE   := $(ALL_VERILOG_INCLUDE)

IVERILOG_OUT := $(TB_NAME).vvp
VERILATOR_OUT_DIR := obj_dir
VERILATOR_BIN_OUT := $(VERILATOR_OUT_DIR)/V$(TB_NAME)
VERILATOR_INC_FLAGS := $(addprefix -I,$(VERILOG_INCLUDE))
VERILATOR_BIN := $(shell command -v verilator 2>/dev/null)
VERILATOR_HAS_BINARY := $(shell [ -n "$(VERILATOR_BIN)" ] && $(VERILATOR_BIN) --help 2>&1 | grep -q -- --binary && echo 1 || echo 0)

.PHONY: help clean compile_sw iverilog_syntax_hdl iverilog_null_compile iverilog_compile_for_simulation iverilog_all verilator_compile_for_simulation verilator_all orfs_synth sta_openroad

help:
	@echo "Targets:"
	@echo "  compile_sw                      - Build ROM/software artifacts in sw/"
	@echo "  iverilog_syntax_hdl            - HDL-only syntax check (includes fixed-point deps)"
	@echo "  iverilog_null_compile          - Alias for HDL-only syntax check"
	@echo "  iverilog_compile_for_simulation - Compile mos_6502_tb with Icarus"
	@echo "  iverilog_all                    - Compile + run mos_6502_tb"
	@echo "  verilator_compile_for_simulation - Compile mos_6502_tb with Verilator"
	@echo "  verilator_all                    - Compile + run mos_6502_tb with Verilator"
	@echo "  orfs_synth                      - ORFS-backed Yosys synthesis"
	@echo "  sta_openroad                    - OpenSTA timing on synthesized netlist"
	@echo "  clean                           - Remove generated build artifacts"

compile_sw:
	$(MAKE) -C sw rom

iverilog_syntax_hdl:
	iverilog -g2012 -t null $(VERILOG_HDL_FILES)

iverilog_null_compile: iverilog_syntax_hdl

iverilog_compile_for_simulation:
	iverilog -g2012 -o $(IVERILOG_OUT) $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)

iverilog_all: iverilog_compile_for_simulation
	vvp $(IVERILOG_OUT)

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

orfs_synth:
	@if [ ! -f "$(YOSYS_BIN)" ]; then \
		echo "[orfs_synth] ERROR: Yosys not found at $(YOSYS_BIN)" 1>&2; \
		exit 1; \
	fi
	@if [ -z "$(ORFS_LIBERTY)" ]; then \
		echo "[orfs_synth] ERROR: no liberty file found under $(ORFS_PLATFORM_DIR)/lib" 1>&2; \
		exit 1; \
	fi
	@if [ "$(ORFS_FRONTEND)" = "slang" ]; then \
		$(YOSYS_BIN) -q \
			-p "plugin -i slang" \
			-p "read_slang --top $(TOP_NAME) --single-unit -j $$(nproc) $(VERILOG_HDL_FILES)" \
			-p "hierarchy -check -top $(TOP_NAME)" \
			-p "synth -top $(TOP_NAME) -flatten" \
			-p "dfflibmap -liberty $(ORFS_LIBERTY)" \
			-p "opt" \
			-p "abc -fast -liberty $(ORFS_LIBERTY)" \
			-p "opt_clean" \
			-p "stat -liberty $(ORFS_LIBERTY)" \
			-p "write_verilog $(TOP_NAME)_orfs_netlist.v" \
			-p "write_json $(TOP_NAME)_orfs.json" \
			-l $(TOP_NAME)_orfs_synth.log; \
	else \
		$(YOSYS_BIN) -q \
			-p "read_verilog -sv $(VERILOG_HDL_FILES)" \
			-p "hierarchy -check -top $(TOP_NAME)" \
			-p "synth -top $(TOP_NAME) -flatten" \
			-p "dfflibmap -liberty $(ORFS_LIBERTY)" \
			-p "opt" \
			-p "abc -fast -liberty $(ORFS_LIBERTY)" \
			-p "opt_clean" \
			-p "stat -liberty $(ORFS_LIBERTY)" \
			-p "write_verilog $(TOP_NAME)_orfs_netlist.v" \
			-p "write_json $(TOP_NAME)_orfs.json" \
			-l $(TOP_NAME)_orfs_synth.log; \
	fi

sta_openroad: orfs_synth
	@if [ ! -f "$(OPENSTA_BIN)" ]; then \
		echo "[sta_openroad] ERROR: OpenSTA not found at $(OPENSTA_BIN)" 1>&2; \
		exit 1; \
	fi
	@{ \
		echo "read_liberty $(ORFS_LIBERTY)"; \
		echo "read_verilog $(TOP_NAME)_orfs_netlist.v"; \
		echo "link_design $(TOP_NAME)"; \
		echo "create_clock -name core_clk -period 10 [get_ports i_clk]"; \
		echo "report_worst_slack -max"; \
		echo "report_worst_slack -min"; \
		echo "report_tns"; \
		echo "report_checks -path_delay max -group_path_count 3 -fields {slew cap input_pins fanout} -digits 4"; \
		echo "exit"; \
	} > $(TOP_NAME)_sta_openroad.tcl
	$(OPENSTA_BIN) $(TOP_NAME)_sta_openroad.tcl > $(TOP_NAME)_sta_openroad.log 2>&1

clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f $(IVERILOG_OUT)
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f $(TOP_NAME)_orfs_netlist.v
	-rm -f $(TOP_NAME)_orfs.json
	-rm -f $(TOP_NAME)_orfs_synth.log
	-rm -f $(TOP_NAME)_sta_openroad.tcl
	-rm -f $(TOP_NAME)_sta_openroad.log
	-rm -rf $(VERILATOR_OUT_DIR)
	$(MAKE) -C sw clean
