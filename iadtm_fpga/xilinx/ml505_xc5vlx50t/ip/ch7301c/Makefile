# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
# Board-local unit (drives ml505's Chrontel CH7301C chip, not reusable IP) -
# IADTM_IP_DIRECTORY still points at the real shared iadtm_ip/ root, needed
# for tools.mk itself plus this unit's cross-unit deps (display/vga,
# peripheral/i2c) in inc/ch7301c_filelist.mk.
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../../../iadtm_ip)
IP_NAME    := display
UNIT_NAME  := ch7301c
TOP_NAME   := ch7301c_dvi_tx
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := ch7301c_init ch7301c_video_if
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_*
	-rm -f *_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all
