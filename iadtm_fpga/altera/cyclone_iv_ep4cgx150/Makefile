PROJECT     := fpga_top
PROJECT_DIR := syn

SW_DIR      := sw
BOOT_ROM_DST := ../../../iadtm_ip/units/cpu/mips32_1x4/hdl/boot_rom.hex
BOOT_ROM_SRC ?= $(SW_DIR)/program.hex
ROM_PROGRAM  ?= main

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../inc/tools.mk)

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
OPENOCD_PATH       := ../../inc/openocd-usb-path
EP4CGX150_SVF      ?= $(PROJECT_DIR)/output_files/$(PROJECT).svf

SOF_CANDIDATES := $(PROJECT_DIR)/output_files/$(PROJECT).sof $(PROJECT_DIR)/$(PROJECT).sof
SOF_FILE    := $(firstword $(wildcard $(SOF_CANDIDATES)))
ifeq ($(SOF_FILE),)
SOF_FILE    := $(PROJECT_DIR)/output_files/$(PROJECT).sof
endif

CABLE       ?= USB-Blaster [$(EP4CGX150_USB_PATH)]

PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf

.PHONY: all build synth fit asm sta bit program sim quartus_sim clean help bootrom_sync quartus_check_ep4cgx150 ocd_check_ep4cgx150 program_openocd

all: bit

build: bit

bootrom_sync:
	@if [ ! -f "$(BOOT_ROM_SRC)" ]; then \
		echo "[bootrom] missing $(BOOT_ROM_SRC), building software image"; \
		$(MAKE) -C $(SW_DIR) all PROGRAM=$(ROM_PROGRAM); \
	fi
	@cp -f "$(BOOT_ROM_SRC)" "$(BOOT_ROM_DST)"
	@echo "[bootrom] synced $(BOOT_ROM_SRC) -> $(BOOT_ROM_DST)"

synth: $(PROJECT_FILE)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

fit: $(PROJECT_FILE)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

asm: $(PROJECT_FILE)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

sta: $(PROJECT_FILE)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

bit: $(PROJECT_FILE) bootrom_sync
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)





ocd_check_ep4cgx150:
	@log=$$(mktemp); \
	rc=0; \
	$(OPENOCD_PATH) $(EP4CGX150_USB_PATH) \
		-f interface/altera-usb-blaster.cfg \
		-c "jtag newtap ep4cgx150 tap -irlen 10 -expected-id $(EP4CGX150_ID) -ignore-version" \
		-c "init" \
		-c "scan_chain" \
		-c "shutdown" >"$$log" 2>&1 || rc=$$?; \
	cat "$$log"; \
	if [ "$$rc" -ne 0 ] || \
	   ! grep -Fqi "tap/device found: $(EP4CGX150_ID)" "$$log" || \
	   grep -Eqi "UNEXPECTED|Unexpected idcode after end of chain|TAP auto[0-9]+\.tap|^Error:" "$$log"; then \
		echo "ERROR: EP4CGX150 JTAG check failed at $(EP4CGX150_USB_PATH)."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	rm -f "$$log"; \
	echo "EP4CGX150 detected successfully at $(EP4CGX150_USB_PATH)."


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


program_openocd: ocd_check_ep4cgx150
	@test -s "$(EP4CGX150_SVF)" || { \
		echo "ERROR: SVF file not found or empty: $(EP4CGX150_SVF)"; \
		echo "Specify it with:"; \
		echo "  make program_openocd EP4CGX150_SVF=/path/to/design.svf"; \
		exit 1; \
	}
	@log=$$(mktemp); \
	rc=0; \
	$(OPENOCD_PATH) $(EP4CGX150_USB_PATH) \
		-f interface/altera-usb-blaster.cfg \
		-c "jtag newtap ep4cgx150 tap -irlen 10 -expected-id $(EP4CGX150_ID) -ignore-version" \
		-c "init" \
		-c "svf {$(abspath $(EP4CGX150_SVF))} -tap ep4cgx150.tap -quiet -progress" \
		-c "shutdown" >"$$log" 2>&1 || rc=$$?; \
	cat "$$log"; \
	if [ "$$rc" -ne 0 ] || \
	   grep -Eqi "UNEXPECTED|^Error:" "$$log" || \
	   ! grep -Fqi "svf file programmed successfully" "$$log"; then \
		echo "ERROR: EP4CGX150 programming failed."; \
		rm -f "$$log"; \
		exit 1; \
	fi; \
	rm -f "$$log"; \
	echo "EP4CGX150 programmed successfully from $(EP4CGX150_SVF)."

sim: quartus_sim

quartus_sim: bit
	$(QUARTUS_EDA) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT) \
	    --simulation --tool=modelsim --format=verilog

clean:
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
	  '  make clean  - remove Quartus-generated build artifacts' \
	  '' \
	  'Variables:' \
	  '  QUARTUS=/path/to/quartus/bin' \
	  '  EP4CGX150_USB_PATH=x-y       # optional override; default is auto-detected' \
	  '  CABLE="USB-Blaster [x-y]"   # optional full Quartus cable override'
