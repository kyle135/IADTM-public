# Author: Kyle D. Gilsdorf
SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := basic_combinational_logic
UNIT_NAME := serial_in_parallel_out
TOP_NAME := serial_in_parallel_out
LIBRELANE_TOP := $(TOP_NAME)
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/basic_combinational_logic/serial_in_parallel_out/inc/serial_in_parallel_out_filelist.mk)
TOPS := $(TOP_NAME)
VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_*
	-rm -f *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir work
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all
