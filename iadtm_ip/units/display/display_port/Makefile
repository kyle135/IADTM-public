SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := display
UNIT_NAME  := display_port
TOP_NAME   := display_port
ORFS_TOP   := $(TOP_NAME)

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd *.vvp *.vcd.fst *.jou *.log *.pb *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
	-rm -f *_orfs_netlist.v *_orfs.json *_orfs_synth.log

iverilog_all: .iverilog.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
orfs_synth:   .orfs.synth.timestamp

.PHONY: clean iverilog_all xilinx_all questa_all orfs_synth
