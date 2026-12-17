# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
ICESUGAR_USBHOST_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
ICESUGAR_USBHOST_HDL_DIRECTORY := $(abspath $(ICESUGAR_USBHOST_DIRECTORY)/hdl)
ICESUGAR_USBHOST_HVL_DIRECTORY := $(abspath $(ICESUGAR_USBHOST_DIRECTORY)/hvl)
ICESUGAR_USBHOST_INCLUDE       := $(abspath $(ICESUGAR_USBHOST_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(ICESUGAR_USBHOST_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(ICESUGAR_USBHOST_HDL_DIRECTORY)/usbh_phy.sv \
	$(ICESUGAR_USBHOST_HDL_DIRECTORY)/usbh_xact.sv \
	$(ICESUGAR_USBHOST_HDL_DIRECTORY)/usbh_hid_host.sv \
	$(ICESUGAR_USBHOST_HDL_DIRECTORY)/usbhost_zedboard.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(ICESUGAR_USBHOST_HVL_DIRECTORY)/usb_hid_dev_model.sv \
	$(ICESUGAR_USBHOST_HVL_DIRECTORY)/usbh_hid_host_tb.sv
