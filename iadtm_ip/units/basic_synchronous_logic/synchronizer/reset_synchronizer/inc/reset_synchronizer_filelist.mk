#---------------------------------------------------------------------------------------
# Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#                  SPDX-License-Identifier: CERN-OHL-P-2.0
#                  Author: Kyle D. Gilsdorf
# Design Name:     basic_synchronous_logic
# Unit Name:       reset_synchronizer
#---------------------------------------------------------------------------------------
CURRENT_MAKEFILE                   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY                 := $(dir $(CURRENT_MAKEFILE))
RESET_SYNCHRONIZER_HDL_DIRECTORY   := $(abspath $(MAKEFILE_DIRECTORY)/../hdl)
RESET_SYNCHRONIZER_HVL_DIRECTORY   := $(abspath $(MAKEFILE_DIRECTORY)/../hvl)
RESET_SYNCHRONIZER_INCLUDE         := $(abspath $(MAKEFILE_DIRECTORY))
export ALL_VERILOG_INCLUDE   += $(RESET_SYNCHRONIZER_INCLUDE)
export ALL_VERILOG_HDL_FILES += \
	$(RESET_SYNCHRONIZER_HDL_DIRECTORY)/reset_synchronizer.sv
export ALL_VERILOG_HVL_FILES += \
	$(RESET_SYNCHRONIZER_HVL_DIRECTORY)/reset_synchronizer_tb.sv
