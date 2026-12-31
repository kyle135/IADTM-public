# Author: Kyle D. Gilsdorf
#   make questa_all       The bench: random voices, every pair of samples held against a model of its own
#   make verilator_all    The same in Verilator
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := audio
UNIT_NAME  := sample_engine
TOP_NAME   := sample_engine
VERILATOR_USE_UVM := 0
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk
TOPS              := sample_engine
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(SAMPLE_ENGINE_DIRECTORY)/hvl/sample_engine_tb.sv
C_INCLUDE         :=
C_FILES           :=
clean:
	-rm -rf obj_dir_* build xsim.dir
	-rm -f *.vcd *.jou *.log *.pb *.wdb *.timestamp .*.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all:    .xilinx.simulate.timestamp
questa_all:    .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all
