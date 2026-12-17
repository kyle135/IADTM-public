# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
ICESUGAR_ETHERNET_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
ICESUGAR_ETHERNET_HDL_DIRECTORY := $(abspath $(ICESUGAR_ETHERNET_DIRECTORY)/hdl)
ICESUGAR_ETHERNET_HVL_DIRECTORY := $(abspath $(ICESUGAR_ETHERNET_DIRECTORY)/hvl)
ICESUGAR_ETHERNET_INCLUDE       := $(abspath $(ICESUGAR_ETHERNET_DIRECTORY)/inc)
# The MAC is the repository's ethernet unit.
ICESUGAR_ETHERNET_MAC_HDL       := $(abspath $(ICESUGAR_ETHERNET_DIRECTORY)/../../../ethernet/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(ICESUGAR_ETHERNET_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(ICESUGAR_ETHERNET_MAC_HDL)/ethernet_mac.sv \
	$(ICESUGAR_ETHERNET_HDL_DIRECTORY)/eth10_tx.sv \
	$(ICESUGAR_ETHERNET_HDL_DIRECTORY)/eth10_rx.sv \
	$(ICESUGAR_ETHERNET_HDL_DIRECTORY)/eth10_responder.sv \
	$(ICESUGAR_ETHERNET_HDL_DIRECTORY)/eth10_zedboard.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(ICESUGAR_ETHERNET_HVL_DIRECTORY)/eth10_zedboard_tb.sv
