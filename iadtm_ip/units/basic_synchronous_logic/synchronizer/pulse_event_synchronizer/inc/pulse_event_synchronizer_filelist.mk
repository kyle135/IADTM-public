#---------------------------------------------------------------------------------------
# Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#                  SPDX-License-Identifier: CERN-OHL-P-2.0
#                  Author: Kyle D. Gilsdorf
# Design Name:     basic_synchronous_logic
# Unit Name:       pulse_event_synchronizer
#---------------------------------------------------------------------------------------
CURRENT_MAKEFILE                         := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY                       := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY                       := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
PULSE_EVENT_SYNCHRONIZER_HDL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/pulse_event_synchronizer/hdl)
PULSE_EVENT_SYNCHRONIZER_HVL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/pulse_event_synchronizer/hvl)
PULSE_EVENT_SYNCHRONIZER_INCLUDE         := $(abspath $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/pulse_event_synchronizer/inc)

# Reused building blocks
include $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/inc/two_stage_synchronizer_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/basic_combinational_logic/code/gray_code/inc/gray_code_filelist.mk

export ALL_VERILOG_INCLUDE   += $(PULSE_EVENT_SYNCHRONIZER_INCLUDE)
export ALL_VERILOG_HDL_FILES += \
	$(PULSE_EVENT_SYNCHRONIZER_HDL_DIRECTORY)/pulse_event_synchronizer.sv
export ALL_VERILOG_HVL_FILES += \
	$(PULSE_EVENT_SYNCHRONIZER_HVL_DIRECTORY)/pulse_event_synchronizer_tb.sv
