#------------------------------------------------------------------------------
# A-E4GX V3.0 (EP4CGX75) image: Quartus project bringup/gx75_bringup
# (PCIe Gen1 x4, 1 GiB DDR2, mips32_1x1; see README.md).
#------------------------------------------------------------------------------
PROJECT     := gx75_bringup
PROJECT_DIR := bringup

THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../inc/tools.mk)

QUARTUS     ?= $(QUARTUS_BIN)

QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_PGM := $(QUARTUS)/quartus_pgm
QUARTUS_CPF := $(QUARTUS)/quartus_cpf

# The USB-Blaster's name follows its USB port and changes across reboots, so
# take the first one jtagconfig lists unless CABLE is given.
CABLE       ?= $(shell $(QUARTUS)/jtagconfig 2>/dev/null | sed -n 's/^1. \(USB-Blaster.*\)$$/\1/p')
SOF_FILE    := $(PROJECT_DIR)/output_files/$(PROJECT).sof
BOOT_HEX    := sw/fw/boot_rom.hex
JIC_FILE    := $(PROJECT_DIR)/output_files/$(PROJECT).jic
FLASH_DEV   := EPCS64           # the fitted flash reports silicon ID 0x16 (64 Mbit), not the M25P128 the docs name
FLASH_BACKUP ?= $(PROJECT_DIR)/flash_backup.jic

# Host PCIe slot of the card. Loading a new image drops the link, so the host
# forgets the device first (pcie-remove) and looks for it again after (pcie-rescan).
PCIE_BDF    ?= 0000:04:00.0

PCIE_IP_DIR := ip/pcie_avmm
PCIE_IP_QIP := $(PCIE_IP_DIR)/gx75_pcie/synthesis/gx75_pcie.qip
QSYS_BIN    := $(QUARTUS_HOME)/sopc_builder/bin

# make flash also needs the card off the host bus while the Serial Flash
# Loader runs, then a reload from flash (K1, or a host power cycle).
.PHONY: all build bit synth fit asm sta program flash flash-backup jic fw pcie-ip pcie-remove pcie-rescan \
        bringup program-bringup clean help

all: bit

build: bit

# Full compile. The boot ROM image (sw/fw/boot_rom.hex) is read at synthesis.
bit: $(PCIE_IP_QIP) $(BOOT_HEX)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

synth: $(PCIE_IP_QIP) $(BOOT_HEX)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

fit:
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

asm:
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

sta:
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

# Load the volatile image over JTAG (the card returns to its flash image on a
# host power cycle).
program: $(SOF_FILE) pcie-remove
	@[ -n "$(CABLE)" ] || { echo "No USB-Blaster found (jtagconfig)"; exit 1; }
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG \
	    --operation="p;$(SOF_FILE)"

# Configuration flash (64 Mbit, EPCS64-compatible) through Altera's Serial Flash Loader,
# which replaces the FPGA's running image while it works.
jic: $(JIC_FILE)

$(JIC_FILE): $(SOF_FILE)
	$(QUARTUS_CPF) -c -d $(strip $(FLASH_DEV)) -s EP4CGX75 $< $@

# Read the current flash contents into FLASH_BACKUP first (kept out of git).
flash-backup: pcie-remove
	@[ -n "$(CABLE)" ] || { echo "No USB-Blaster found (jtagconfig)"; exit 1; }
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG \
	    --operation="ei;$(FLASH_BACKUP);$(strip $(FLASH_DEV))"

flash: $(JIC_FILE) pcie-remove
	@[ -n "$(CABLE)" ] || { echo "No USB-Blaster found (jtagconfig)"; exit 1; }
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG --operation="ipv;$(JIC_FILE)"
	@echo "Flash written. Press K1 (or power-cycle the host) to load it, then: make pcie-rescan"

# Firmware: boot ROM image and the demo program (sw/fw/Makefile)
fw:
	$(MAKE) -C sw/fw boot app

pcie-ip: $(PCIE_IP_QIP)

$(PCIE_IP_QIP): $(PCIE_IP_DIR)/gx75_pcie.tcl
	@# qsys-generate runs qmegawiz for the transceiver; without Quartus on PATH
	@# it writes a PLL with zero multiply/divide factors.
	cd $(PCIE_IP_DIR) && PATH=$(QUARTUS_BIN):$(QSYS_BIN):$$PATH qsys-script --script=gx75_pcie.tcl
	cd $(PCIE_IP_DIR) && PATH=$(QUARTUS_BIN):$(QSYS_BIN):$$PATH qsys-generate gx75_pcie.qsys \
	    --synthesis=VERILOG --part=EP4CGX75CF23I7

pcie-remove:
	@if [ -e /sys/bus/pci/devices/$(PCIE_BDF) ]; then \
	    echo 1 | sudo tee /sys/bus/pci/devices/$(PCIE_BDF)/remove >/dev/null; \
	    echo "Removed $(PCIE_BDF) from the host"; fi

pcie-rescan:
	echo 1 | sudo tee /sys/bus/pci/rescan >/dev/null
	@# The resource files appear after the add event, so re-run the udev rule.
	@sleep 1; sudo udevadm trigger --action=change /sys/bus/pci/devices/$(PCIE_BDF) && sleep 1

# Earlier names of the same targets
bringup: bit
program-bringup: program

clean:
	rm -rf bringup/db bringup/incremental_db bringup/output_files
	rm -f  bringup/*.rpt bringup/*.smsg bringup/*.log

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make bit          - full compile (synth -> fit -> asm -> sta) of bringup/gx75_bringup' \
	  '  make synth | fit | asm | sta - one Quartus step' \
	  '  make program      - load the .sof over JTAG (removes the PCIe device first)' \
	  '  make pcie-rescan  - ask the host to enumerate PCIe again (after program)' \
	  '  make flash-backup - read the configuration flash into bringup/flash_backup.jic' \
	  '  make flash        - write the image to the configuration flash (.jic), then press K1' \
	  '  make fw           - build the boot ROM image and the demo program (sw/fw)' \
	  '  make pcie-ip      - generate the PCIe Platform Designer system (ip/pcie_avmm)' \
	  '  make clean        - remove Quartus build output' \
	  '' \
	  'Variables:' \
	  '  CABLE="USB-Blaster [x-y]" (default: first jtagconfig entry)  PCIE_BDF=0000:bb:dd.f  QUARTUS=/path/to/quartus/bin'
