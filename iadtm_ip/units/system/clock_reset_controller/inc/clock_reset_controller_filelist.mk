#---------------------------------------------------------------------------------------
# Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#                  SPDX-License-Identifier: CERN-OHL-P-2.0
#                  Author: Kyle D. Gilsdorf
# Design Name:     system
# Unit Name:       clock_reset_controller
# XXX_VERILOG_HDL_FILES: required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: required for simulation only
#---------------------------------------------------------------------------------------
CURRENT_MAKEFILE                       := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY                     := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY                     := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
CLOCK_RESET_CONTROLLER_HDL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/system/clock_reset_controller/hdl)
CLOCK_RESET_CONTROLLER_HVL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/system/clock_reset_controller/hvl)
CLOCK_RESET_CONTROLLER_INCLUDE         := $(abspath $(IADTM_IP_DIRECTORY)/units/system/clock_reset_controller/inc)

# Reused synchronisers
include $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/reset_synchronizer/inc/reset_synchronizer_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/inc/two_stage_synchronizer_filelist.mk

export ALL_VERILOG_INCLUDE   += $(CLOCK_RESET_CONTROLLER_INCLUDE)
export ALL_VERILOG_HDL_FILES += \
	$(CLOCK_RESET_CONTROLLER_HDL_DIRECTORY)/glitch_free_clock_mux.sv \
	$(CLOCK_RESET_CONTROLLER_HDL_DIRECTORY)/clock_reset_controller.sv
export ALL_VERILOG_HVL_FILES += \
	$(CLOCK_RESET_CONTROLLER_HVL_DIRECTORY)/clock_reset_controller_tb.sv
