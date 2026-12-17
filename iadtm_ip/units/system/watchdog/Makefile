# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME                 := system
UNIT_NAME               := watchdog
TOP_NAME                := watchdog
LIBRELANE_TOP           := $(TOP_NAME)
LIBRELANE_CLOCK_PORT    := i_clk
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
# The bench also drives clock_reset_controller's watchdog input (part C)
include $(abspath $(IADTM_IP_DIRECTORY)/units/system/clock_reset_controller/inc/clock_reset_controller_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_* xsim.dir work .xilinx_synth
	-rm -f *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all
