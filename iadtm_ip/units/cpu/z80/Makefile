#------------------------------------------------------------------------------
# Z80 local build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY  := $(dir $(CURRENT_MAKEFILE))

TOP_NAME      := z80
TB_NAME       := z80_tb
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

include $(abspath $(MAKEFILE_DIRECTORY)/inc/z80_filelist.mk)

VERILOG_HDL_FILES := $(ALL_VERILOG_HDL_FILES)
VERILOG_HVL_FILES := $(ALL_VERILOG_HVL_FILES)

IVERILOG_OUT := $(TB_NAME).vvp

.PHONY: help clean iverilog_compile_for_simulation iverilog_all orfs_synth sta_openroad sw_all sw_all_images

help:
	@echo "Targets:"
	@echo "  iverilog_compile_for_simulation  - Compile z80_tb with Icarus"
	@echo "  iverilog_all                     - Compile + run z80_tb"
	@echo "  sw_all                           - Build Z80 software harness outputs"
	@echo "  sw_all_images                    - Build all software harness images"
	@echo "  orfs_synth                       - ORFS-backed Yosys synthesis"
	@echo "  sta_openroad                     - OpenSTA timing on synthesized netlist"
	@echo "  clean                            - Remove generated build artifacts"

sw_all:
	$(MAKE) -C sw all

sw_all_images:
	$(MAKE) -C sw all_images

iverilog_compile_for_simulation:
	iverilog -g2012 -o $(IVERILOG_OUT) $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)

iverilog_all: iverilog_compile_for_simulation
	vvp $(IVERILOG_OUT)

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
	-rm -f $(IVERILOG_OUT)
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -f $(TOP_NAME)_orfs_netlist.v
	-rm -f $(TOP_NAME)_orfs.json
	-rm -f $(TOP_NAME)_orfs_synth.log
	-rm -f $(TOP_NAME)_sta_openroad.tcl
	-rm -f $(TOP_NAME)_sta_openroad.log
