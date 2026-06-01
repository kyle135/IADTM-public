SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := fifo
UNIT_NAME  := fifo_asynchronous
# Memory is inferred inside true_dual_port_memory; keep it as a primitive
# rather than letting OpenROAD expand every bit to a flip-flop.
ORFS_PRESERVE_MEMORIES := 1
ORFS_FRONTEND          := slang
# TB module is fifo_asynchronous_uvm_tb in hvl/fifo_asynchronous_uvm_tb.sv;
# DUT remains fifo_asynchronous (instantiated by the TB).
TOP_NAME   := fifo_asynchronous_uvm
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
iverilog_all: .iverilog.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

.PHONY: clean iverilog_all xilinx_all questa_all
