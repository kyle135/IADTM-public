# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
OMDAZZ_VGA_SDCARD_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY := $(OMDAZZ_VGA_SDCARD_DIRECTORY)/syn/rzrd_pin_scan
#----------------------------------------------------------------------------------------
# The unit has no reusable RTL (see NO_HDL.md). The RZRD scan image is board-specific and
# uses the Intel altsource_probe primitive, so it stays out of ALL_VERILOG_HDL_FILES.
OMDAZZ_VGA_SDCARD_SCAN_FILES := \
	$(OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY)/omdazz_rzrd_pin_scan.sv \
	$(OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY)/omdazz_rzrd_pin_scan.qsf \
	$(OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY)/pin_list.txt \
	$(OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY)/scan.tcl \
	$(OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY)/analyze.py \
	$(OMDAZZ_VGA_SDCARD_SCAN_DIRECTORY)/run.sh
