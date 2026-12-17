
#---------------------------------------------------------------------------------------
# Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#                  SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:         It's All Digital To Me
# Author:          Kyle D. Gilsdorf
# Design Name:     memory
# Unit Name:       zbt_sram_controller
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE                     := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY                   := $(dir $(CURRENT_MAKEFILE))
ZBT_SRAM_CONTROLLER_DIRECTORY        := $(abspath $(MAKEFILE_DIRECTORY)/..)
ZBT_SRAM_CONTROLLER_HDL_DIRECTORY    := $(abspath $(ZBT_SRAM_CONTROLLER_DIRECTORY)/hdl)
ZBT_SRAM_CONTROLLER_HVL_DIRECTORY    := $(abspath $(ZBT_SRAM_CONTROLLER_DIRECTORY)/hvl)
ZBT_SRAM_CONTROLLER_INCLUDE          := $(abspath $(ZBT_SRAM_CONTROLLER_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(ZBT_SRAM_CONTROLLER_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(ZBT_SRAM_CONTROLLER_HDL_DIRECTORY)/zbt_sram_controller.sv \
	$(ZBT_SRAM_CONTROLLER_HDL_DIRECTORY)/sram_walking_bist.sv

ALL_VERILOG_HVL_FILES += \
	$(ZBT_SRAM_CONTROLLER_HVL_DIRECTORY)/zbt_sram_controller_tb.sv
