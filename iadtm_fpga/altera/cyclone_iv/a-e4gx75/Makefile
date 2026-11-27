PROJECT     := fpga_top
PROJECT_DIR := syn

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

CABLE       ?= USB-Blaster [3-9.2]
SOF_FILE    := $(PROJECT_DIR)/output_files/$(PROJECT).sof

PROJECT_FILE := $(PROJECT_DIR)/$(PROJECT).qpf

# Stage-1 bring-up image (bringup/): clocks, buttons, PERST#, LEDs, JTAG debug
BRINGUP     := gx75_bringup
BRINGUP_DIR := bringup
BRINGUP_SOF := $(BRINGUP_DIR)/output_files/$(BRINGUP).sof

# Host PCIe slot of the card. Loading a new image drops the link, so the host
# forgets the device first (pcie-remove) and looks for it again after (pcie-rescan).
PCIE_BDF    ?= 0000:04:00.0

.PHONY: all build synth fit asm sta bit program sim quartus_sim clean help \
        bringup program-bringup pcie-remove pcie-rescan pcie-ip

all: bit

build: bit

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

bit: $(PROJECT_FILE)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

program: $(SOF_FILE) pcie-remove
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG \
	    --operation="p;$(SOF_FILE)"

PCIE_IP_DIR := ip/pcie_avmm
PCIE_IP_QIP := $(PCIE_IP_DIR)/gx75_pcie/synthesis/gx75_pcie.qip
QSYS_BIN    := $(QUARTUS_HOME)/sopc_builder/bin

pcie-ip: $(PCIE_IP_QIP)

$(PCIE_IP_QIP): $(PCIE_IP_DIR)/gx75_pcie.tcl
	@# qsys-generate runs qmegawiz for the transceiver; without Quartus on PATH
	@# it writes a PLL with zero multiply/divide factors.
	cd $(PCIE_IP_DIR) && PATH=$(QUARTUS_BIN):$(QSYS_BIN):$$PATH qsys-script --script=gx75_pcie.tcl
	cd $(PCIE_IP_DIR) && PATH=$(QUARTUS_BIN):$(QSYS_BIN):$$PATH qsys-generate gx75_pcie.qsys \
	    --synthesis=VERILOG --part=EP4CGX75CF23I7

bringup: $(PCIE_IP_QIP)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
	    $(BRINGUP_DIR)/$(BRINGUP) -c $(BRINGUP)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
	    $(BRINGUP_DIR)/$(BRINGUP) -c $(BRINGUP)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
	    $(BRINGUP_DIR)/$(BRINGUP) -c $(BRINGUP)
	$(QUARTUS_STA) $(BRINGUP_DIR)/$(BRINGUP) -c $(BRINGUP)

program-bringup: $(BRINGUP_SOF) pcie-remove
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG \
	    --operation="p;$(BRINGUP_SOF)"

pcie-remove:
	@if [ -e /sys/bus/pci/devices/$(PCIE_BDF) ]; then \
	    echo 1 | sudo tee /sys/bus/pci/devices/$(PCIE_BDF)/remove >/dev/null; \
	    echo "Removed $(PCIE_BDF) from the host"; fi

pcie-rescan:
	echo 1 | sudo tee /sys/bus/pci/rescan >/dev/null
	@# The resource files appear after the add event, so re-run the udev rule.
	@sleep 1; sudo udevadm trigger --action=change /sys/bus/pci/devices/$(PCIE_BDF) && sleep 1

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
	rm -rf $(BRINGUP_DIR)/db $(BRINGUP_DIR)/incremental_db $(BRINGUP_DIR)/output_files

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make synth  - run Analysis & Synthesis (quartus_map)' \
	  '  make fit    - run Fitter / place-and-route (quartus_fit)' \
	  '  make asm    - run Assembler / generate .sof (quartus_asm)' \
	  '  make sta    - run Static Timing Analysis (quartus_sta)' \
	  '  make bit    - full compile: synth -> fit -> asm -> sta' \
		  '  make sim    - generate Quartus simulation files for Questa/ModelSim' \
		  '  make quartus_sim - alias of sim' \
	  '  make pcie-ip         - generate the PCIe Platform Designer system (ip/pcie_avmm)' \
	  '  make bringup         - compile the bring-up image (bringup/)' \
	  '  make program-bringup - load it over JTAG (removes the PCIe device first)' \
	  '  make pcie-rescan     - ask the host to enumerate PCIe again' \
	  '  make clean  - remove Quartus-generated build artifacts' \
	  '' \
	  'Variables:' \
	  '  QUARTUS=/path/to/quartus/bin'
