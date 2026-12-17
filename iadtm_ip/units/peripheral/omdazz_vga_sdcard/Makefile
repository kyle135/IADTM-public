# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# OMDAZZ VGA & SD Card module: board-support notes and the RZRD pin-coupling scan.
# The unit has no reusable RTL and no simulation bench, so it does not include tools.mk
# and has no verilator_all target (the regression skips it).
#----------------------------------------------------------------------------------------
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := peripheral
UNIT_NAME  := omdazz_vga_sdcard
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

# JTAG cable for the scan, e.g. HW="USB-Blaster [3-2.2]"; empty uses the first one found.
HW ?=

.PHONY: help sources rzrd_pin_scan clean
.DEFAULT_GOAL := help

help:
	@echo "OMDAZZ VGA & SD Card targets:"
	@echo "  sources        list the RZRD pin-scan sources"
	@echo "  rzrd_pin_scan  build the scan image if needed, load it over JTAG, scan"
	@echo "                 the RZRD pins and print the ladder groups (HW=<cable>)"
	@echo "  clean          remove the Quartus build of the scan"

sources:
	@printf '%s\n' $(OMDAZZ_VGA_SDCARD_SCAN_FILES)

rzrd_pin_scan:
	$(OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY)/run.sh $(if $(HW),"$(HW)")

clean:
	cd $(OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY) && rm -rf db incremental_db output_files \
		compile.log scan.out *.rpt *.summary *.smsg *.done *.pin *.jdi *.sld *.qws
