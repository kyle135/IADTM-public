# Author: Kyle D. Gilsdorf
ETH_INC_MAKEFILE    := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
ETH_INC_DIR         := $(dir $(ETH_INC_MAKEFILE))
ETH_HDL_DIRECTORY   := $(abspath $(ETH_INC_DIR)/../hdl)
ETH_HVL_DIRECTORY   := $(abspath $(ETH_INC_DIR)/../hvl)

export ALL_VERILOG_INCLUDE   +=

export ALL_VERILOG_HDL_FILES += \
	$(ETH_HDL_DIRECTORY)/ethernet_mac.sv

export ALL_VERILOG_HVL_FILES += \
	$(ETH_HVL_DIRECTORY)/ethernet_mac_tb.sv
