#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me (c) 2026 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Design Name:     system
# Unit Name:       watchdog
#---------------------------------------------------------------------------------------
CURRENT_MAKEFILE         := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY       := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
WATCHDOG_HDL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/system/watchdog/hdl)
WATCHDOG_HVL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/system/watchdog/hvl)
WATCHDOG_INCLUDE         := $(abspath $(IADTM_IP_DIRECTORY)/units/system/watchdog/inc)

include $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/inc/two_stage_synchronizer_filelist.mk

export ALL_VERILOG_INCLUDE   += $(WATCHDOG_INCLUDE)
export ALL_VERILOG_HDL_FILES += \
	$(WATCHDOG_HDL_DIRECTORY)/watchdog.sv
export ALL_VERILOG_HVL_FILES += \
	$(WATCHDOG_HVL_DIRECTORY)/watchdog_tb.sv
