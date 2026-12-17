# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME                 := basic_synchronous_logic
UNIT_NAME               := pulse_event_synchronizer
TOP_NAME                := pulse_event_synchronizer
LIBRELANE_DIE_AREA      := 0 0 100 100
LIBRELANE_CLOCK_PORT    := i_clk
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/basic_synchronous_logic/synchronizer/pulse_event_synchronizer/inc/pulse_event_synchronizer_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_* xsim.dir
	-rm -f *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all
