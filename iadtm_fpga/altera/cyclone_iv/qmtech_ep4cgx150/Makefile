# Author: Kyle D. Gilsdorf
PROJECT     := fpga_top
PROJECT_DIR := syn
# Quartus revision: fpga_top (D-caches on, the default) or fpga_top_nodc (fpga_top.qsf plus DCACHE_ENABLE = 0)
REV         ?= $(PROJECT)

SW_DIR      := sw
BOOT_ROM_DST := ../../../../iadtm_ip/units/cpu/mips32_1x4/hdl/boot_rom.hex
BOOT_ROM_SRC ?= $(SW_DIR)/program.hex
ROM_PROGRAM  ?= main

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../inc/tools.mk)

QUARTUS     ?= $(QUARTUS_BIN)

QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_PGM := $(QUARTUS)/quartus_pgm
QUARTUS_EDA := $(QUARTUS)/quartus_eda

# ----------------------------------------------------------------------
# EP4CGX150 OpenOCD programming
# ----------------------------------------------------------------------
# USB topology changes across reconnects; callers may still override this value.
EP4CGX150_USB_PATH ?= $(shell jtagconfig 2>/dev/null | awk '/USB-Blaster/ { sub(/^.*\[/, ""); sub(/\].*$$/, ""); print; exit }')
EP4CGX150_ID       := 0x028040dd
OPENOCD_PATH       := ../../../inc/openocd-usb-path
EP4CGX150_SVF      ?= $(PROJECT_DIR)/output_files/$(REV).svf

SOF_CANDIDATES := $(PROJECT_DIR)/output_files/$(REV).sof $(PROJECT_DIR)/$(REV).sof
SOF_FILE    := $(firstword $(wildcard $(SOF_CANDIDATES)))
ifeq ($(SOF_FILE),)
SOF_FILE    := $(PROJECT_DIR)/output_files/$(REV).sof
endif

CABLE       ?= USB-Blaster [$(EP4CGX150_USB_PATH)]

PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf

.PHONY: all build synth fit asm sta bit program sim quartus_sim clean help bootrom_sync quartus_check_ep4cgx150 ocd_check_ep4cgx150 program_openocd sdram_refresh_check hvl_check stage0_boot_check stage0_boot_check_cpu uart_echo_check dcache_board_check fetchcpi_board_check perfcnt_board_check dport_apb_path_check

all: bit

build: bit

# The default image is rebuilt every time (make is incremental), so a stale
# sw/program.hex never reaches the bitstream; an overridden BOOT_ROM_SRC is copied as is.
bootrom_sync:
ifeq ($(BOOT_ROM_SRC),$(SW_DIR)/program.hex)
	@$(MAKE) -C $(SW_DIR) all PROGRAM=$(ROM_PROGRAM)
endif
	@test -f "$(BOOT_ROM_SRC)" || { echo "[bootrom] missing $(BOOT_ROM_SRC)"; exit 1; }
	@cp -f "$(BOOT_ROM_SRC)" "$(BOOT_ROM_DST)"
	@echo "[bootrom] synced $(BOOT_ROM_SRC) -> $(BOOT_ROM_DST)"

synth: $(PROJECT_FILE)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(REV)

fit: $(PROJECT_FILE)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(REV)

asm: $(PROJECT_FILE)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(REV)

sta: $(PROJECT_FILE)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(REV)

bit: $(PROJECT_FILE) bootrom_sync
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(REV)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(REV)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(REV)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(REV)

quartus_check_ep4cgx150:
	@log=$$(mktemp); \
	if ! command -v jtagconfig >/dev/null 2>&1; then \
		echo "ERROR: jtagconfig not found in PATH."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	jtagconfig --debug >"$$log" 2>&1 || { \
		cat "$$log"; \
		echo "ERROR: jtagconfig --debug failed."; \
		rm -f "$$log"; \
		exit 1; \
	}; \
	cat "$$log"; \
	if ! grep -Fq "USB-Blaster [$(EP4CGX150_USB_PATH)]" "$$log"; then \
		echo "ERROR: USB-Blaster [$(EP4CGX150_USB_PATH)] was not enumerated by jtagconfig."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	if ! grep -Fq "028040DD" "$$log"; then \
		echo "ERROR: EP4CGX150 IDCODE 028040DD was not reported by jtagconfig."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	if ! grep -Fq "Captured Bypass chain = (0) [1]" "$$log"; then \
		echo "ERROR: Quartus reports a non-single-bit JTAG bypass chain on $(EP4CGX150_USB_PATH)."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	rm -f "$$log"; \
	echo "Quartus reports a clean single-device JTAG chain on $(EP4CGX150_USB_PATH)."


program: quartus_check_ep4cgx150
	@test -s "$(SOF_FILE)" || { \
		echo "ERROR: SOF file not found or empty: $(SOF_FILE)"; \
		echo "Build it first with: make bit"; \
		echo "Or override it with: make program SOF_FILE=/path/to/design.sof"; \
		exit 1; \
	}
	sed -i \
	    -e 's|Path("[^"]*")|Path("")|' \
	    -e 's|File("[^"]*")|File("$(abspath $(SOF_FILE))")|' \
	    syn/jtag_chain.cdf
	$(QUARTUS_PGM) -c "$(CABLE)" syn/jtag_chain.cdf



sim: quartus_sim

quartus_sim: bit
	$(QUARTUS_EDA) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(REV) \
	    --simulation --tool=modelsim --format=verilog

# ----------------------------------------------------------------------
# SDRAM refresh-interval check (Verilator): each controller at the clock the
# board runs it at, under back-to-back random traffic, and the two burst-capable
# engines again with 8-word bursts. Fields: ENGINE CLK_HZ REF_ROWS BURST_LEN source
# (see hvl/sdram_refresh_tb.sv). The burst-capable engines are the shared
# iadtm_ip/units/peripheral/sdram ones; the HY57V641620 engine is the board's copy.
# ----------------------------------------------------------------------
SDRAM_IP_HDL    := ../../../../iadtm_ip/units/peripheral/sdram/hdl
REFRESH_CONFIGS := 0:25000000:8192:1:$(SDRAM_IP_HDL)/sdram_256m16_controller.sv \
                   1:50000000:8192:1:$(SDRAM_IP_HDL)/sdram_512m16_controller.sv \
                   2:20000000:4096:1:hdl/sdram_hy57v641620_controller.sv \
				   0:25000000:8192:8:$(SDRAM_IP_HDL)/sdram_256m16_controller.sv \
                   1:50000000:8192:8:$(SDRAM_IP_HDL)/sdram_512m16_controller.sv

sdram_refresh_check:
	@rm -f sdram_refresh.log
	@set -e; for cfg in $(REFRESH_CONFIGS); do \
		e=$${cfg%%:*}; rest=$${cfg#*:}; hz=$${rest%%:*}; rest=$${rest#*:}; rows=$${rest%%:*}; rest=$${rest#*:}; \
		bl=$${rest%%:*}; src=$${rest#*:}; \
		$(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
		    --top-module sdram_refresh_tb -GENGINE=$$e -GCLK_HZ=$$hz -GREF_ROWS=$$rows -GBURST_LEN=$$bl \
		    --Mdir obj_refresh_$${e}_bl$$bl -o sim $$src hvl/sdram_refresh_tb.sv > obj_refresh_$${e}_bl$$bl.log 2>&1 \
		    || { cat obj_refresh_$${e}_bl$$bl.log; exit 1; }; \
		./obj_refresh_$${e}_bl$$bl/sim | tee -a sdram_refresh.log | grep '^\[sdram_refresh_tb\]'; \
	done

# ----------------------------------------------------------------------
# Board verification suite (Verilator): hvl/fpga_top_tb.sv runs the SDRAM controller
# and apb_sdram checkers against hvl/sdram_model.sv (see the harness header).
# ----------------------------------------------------------------------
HVL_CHECK_SRCS := $(SDRAM_IP_HDL)/sdram_256m16_controller.sv $(SDRAM_IP_HDL)/sdram_512m16_controller.sv \
                  $(SDRAM_IP_HDL)/sdram_hy57v641620_controller.sv \
                  ../../../../iadtm_ip/units/apb/apb_sdram/hdl/apb_sdram.sv \
                  hvl/sdram_model.sv hvl/sdram_512m16_controller_tb.sv hvl/apb_sdram_cdc_tb.sv \
                  hvl/fpga_top_tb.sv

hvl_check:
	@rm -f hvl_check.log
	$(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module fpga_top_tb --Mdir obj_hvl_check -o sim $(HVL_CHECK_SRCS) > obj_hvl_check.log 2>&1 \
	    || { cat obj_hvl_check.log; exit 1; }
	./obj_hvl_check/sim | tee hvl_check.log | grep -E '^\[FAIL\]|^\[VIOL\]|^  '
	@grep -q 'RESULT: PASS' hvl_check.log

# ----------------------------------------------------------------------
# Stage-0 boot check (Verilator): hvl/stage0_boot_tb.sv runs fpga_top, built from the
# Quartus project's source list, with hvl/sys_pll_model.sv for hdl/sys_pll.v (an altpll),
# hvl/sld_virtual_jtag_model.sv (idle) for the debug node, and
# hvl/sdram_model.sv on SDRAM #1 (see the bench header). stage0_boot_check drives the
# CPU-side buses with bus-functional models and checks the boot ROM decode on both
# ports. stage0_boot_check_cpu boots the cores instead: the stage-0 image on core 0 and
# on core 1, and sw/src/bootrom_dport_test.c on core 0.
# Run fields: PROGRAM:MODE:CORES.
# ----------------------------------------------------------------------
STAGE0_OBJ      := obj_stage0_boot
STAGE0_RUNS     := main:bfm:0
STAGE0_CPU_RUNS := main:stage0:1 main:stage0:2 bootrom_dport_test:dport_test:1
STAGE0_UART_RUNS := main:uart:1
STAGE0_VFLAGS   :=
STAGE0_RTL_SRCS := $(addprefix $(PROJECT_DIR)/,$(shell tr -d '\r' < $(PROJECT_DIR)/$(PROJECT).qsf | \
                   awk '$$3 ~ /^(SYSTEM)?VERILOG_FILE$$/ && $$4 !~ /sys_pll\.v$$/ {print $$4}'))

stage0_boot_check:
	@rm -f stage0_boot_check.log
	@for prog in $(sort $(foreach r,$(STAGE0_RUNS),$(word 1,$(subst :, ,$(r))))); do \
		$(MAKE) --no-print-directory -C $(SW_DIR) PROGRAM=$$prog out/$$prog.hex > /dev/null || exit 1; \
	done
	$(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv +define+ALTERA_DUAL_PORT_RAM=1 \
	    --top-module stage0_boot_tb -GHEX_FILE='"$(abspath $(STAGE0_OBJ))/boot_rom.hex"' $(STAGE0_VFLAGS) \
	    --Mdir $(STAGE0_OBJ) -o sim $(STAGE0_RTL_SRCS) hvl/sys_pll_model.sv hvl/sld_virtual_jtag_model.sv hvl/sdram_model.sv \
	    hvl/stage0_boot_tb.sv > $(STAGE0_OBJ).log 2>&1 || { cat $(STAGE0_OBJ).log; exit 1; }
	@set -e; for run in $(STAGE0_RUNS); do \
		prog=$${run%%:*}; rest=$${run#*:}; mode=$${rest%%:*}; cores=$${rest#*:}; \
		elf=$(SW_DIR)/out/$$prog.elf; \
		cp -f $(SW_DIR)/out/$$prog.hex $(STAGE0_OBJ)/boot_rom.hex; \
		main=$$(readelf -s $$elf | awk '$$8 == "main" {print $$2}'); \
		park=$$(readelf -s $$elf | awk '$$8 == "park" {print $$2}'); \
		./$(STAGE0_OBJ)/sim +MODE=$$mode +CORES=$$cores +MAIN=$$main +PARK=$$park | tee -a stage0_boot_check.log \
		    | grep -E '^\[stage0_boot_tb\]|^\[FAIL\]'; \
	done
	@test "$$(grep -c 'RESULT: PASS' stage0_boot_check.log)" -eq $(words $(STAGE0_RUNS))

stage0_boot_check_cpu: STAGE0_RUNS = $(STAGE0_CPU_RUNS)
stage0_boot_check_cpu: stage0_boot_check

# sw/src/main.c over the UART pins at 9600 8N1: banner, then echo (~120 ms simulated)
uart_echo_check: STAGE0_RUNS = $(STAGE0_UART_RUNS)
uart_echo_check: stage0_boot_check

# sw/src/dctest.c (FEAT-015 D-cache test) on all four cores, with fpga_top's D-caches
# on (obj_stage0_boot, the default) and off (obj_stage0_boot_nodc, DCACHE_ENABLE = 0)
dcache_board_check:
	@$(MAKE) --no-print-directory stage0_boot_check STAGE0_RUNS=dctest:dcache:f
	@$(MAKE) --no-print-directory stage0_boot_check STAGE0_RUNS=dctest:dcache:f \
	    STAGE0_OBJ=obj_stage0_boot_nodc STAGE0_VFLAGS=-GDCACHE_ENABLE=0

# sw/src/perfcnt.c (FEAT-026 performance counters, FEAT-044 PRId/Config) on all four cores, D-caches on and off
perfcnt_board_check:
	@$(MAKE) --no-print-directory stage0_boot_check STAGE0_RUNS=perfcnt:perfcnt:f
	@$(MAKE) --no-print-directory stage0_boot_check STAGE0_RUNS=perfcnt:perfcnt:f \
	    STAGE0_OBJ=obj_stage0_boot_nodc STAGE0_VFLAGS=-GDCACHE_ENABLE=0

# sw/src/fetchcpi.c (FEAT-039/042) on core 0 in fpga_top: cycles to compare with the board
fetchcpi_board_check:
	@$(MAKE) --no-print-directory stage0_boot_check STAGE0_RUNS=fetchcpi:fetchcpi:1

DPORT_PATH_SRCS := ../../../../iadtm_ip/units/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv \
                   ../../../../iadtm_ip/units/cpu/mips32_1/data_memory/hdl/data_memory.sv \
                   ../../../../iadtm_ip/units/cpu/mips32_1x4/hdl/ahb_4_to_1_arbiter.sv \
                   ../../../../iadtm_ip/units/apb/hdl/ahb_to_apb_bridge.sv

dport_apb_path_check:
	@rm -f dport_apb_path_check.log
	$(VERILATOR) --binary --timing -Wno-fatal -Wno-lint -Wno-style -sv \
	    --top-module dport_apb_path_tb --Mdir obj_dport_apb_path -o sim $(DPORT_PATH_SRCS) \
	    hvl/dport_apb_path_tb.sv > obj_dport_apb_path.log 2>&1 \
	    || { cat obj_dport_apb_path.log; exit 1; }
	./obj_dport_apb_path/sim | tee dport_apb_path_check.log | grep '^\[dport_apb_path_tb\]'
	@grep -q 'RESULT: PASS' dport_apb_path_check.log

clean:
	rm -rf obj_dport_apb_path obj_dport_apb_path.log dport_apb_path_check.log
	rm -rf $(STAGE0_OBJ) $(STAGE0_OBJ).log obj_stage0_boot_nodc obj_stage0_boot_nodc.log stage0_boot_check.log
	rm -rf obj_hvl_check obj_hvl_check.log hvl_check.log
	rm -rf obj_refresh_* sdram_refresh.log
	rm -rf $(PROJECT_DIR)/db
	rm -rf $(PROJECT_DIR)/incremental_db
	rm -rf $(PROJECT_DIR)/output_files
	rm -f  $(PROJECT_DIR)/*.rpt
	rm -f  $(PROJECT_DIR)/*.smsg

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make synth  - run Analysis & Synthesis (quartus_map)' \
	  '  make fit    - run Fitter / place-and-route (quartus_fit)' \
	  '  make asm    - run Assembler / generate .sof (quartus_asm)' \
	  '  make sta    - run Static Timing Analysis (quartus_sta)' \
	  '  make bit    - full compile: synth -> fit -> asm -> sta' \
	  '  make quartus_check_ep4cgx150 - verify Quartus sees a clean single-device JTAG chain' \
	  '  make program - program .sof over Quartus JTAG via Chain1.cdf' \
	  '  make program_openocd - program .svf over OpenOCD (debug/fallback path)' \
		  '  make sim    - generate Quartus simulation files for Questa/ModelSim' \
		  '  make quartus_sim - alias of sim' \
	  '  make sdram_refresh_check - simulate the SDRAM refresh interval of each controller' \
	  '  make hvl_check - run the SDRAM controller and apb_sdram checkers (Verilator)' \
	  '  make stage0_boot_check - check the boot ROM decode on both CPU ports (Verilator)' \
	  '  make stage0_boot_check_cpu - boot the cores from the stage-0 image' \
	  '  make uart_echo_check - stage-0 banner and echo over the UART pins at 9600 8N1' \
	  '  make dcache_board_check - sw/src/dctest.c on four cores, D-caches on and off' \
	  '  make fetchcpi_board_check - sw/src/fetchcpi.c in fpga_top, cycles to compare with the board' \
	  '  make perfcnt_board_check - sw/src/perfcnt.c: CP0 performance counters, D-caches on and off' \
	  '  make dport_apb_path_check - check the CPU data-to-APB path at 0x1000_0080' \
	  '  make clean  - remove Quartus-generated build artifacts' \
	  '' \
	  'Variables:' \
	  '  REV=fpga_top_nodc           # Quartus revision with the D-caches off (default fpga_top, on)' \
	  '  ROM_PROGRAM=<name>          # sw/src/<name>.c in the boot ROM (default main)' \
	  '  QUARTUS=/path/to/quartus/bin' \
	  '  EP4CGX150_USB_PATH=x-y       # optional override; default is auto-detected' \
	  '  CABLE="USB-Blaster [x-y]"   # optional full Quartus cable override'
