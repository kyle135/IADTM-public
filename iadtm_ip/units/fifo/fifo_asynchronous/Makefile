# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := fifo
UNIT_NAME  := fifo_asynchronous
# Memory is inferred inside true_dual_port_memory; keep it as a primitive
# rather than expanding every bit to a flip-flop.
# verilator_all runs the self-checking bench, fifo_asynchronous_tb in
# hvl/fifo_asynchronous_tb.sv. The UVM environment's top is fifo_asynchronous_uvm_tb
# in hvl/fifo_asynchronous_uvm_tb.sv: make verilator_all TOPS=fifo_asynchronous_uvm
TOP_NAME   := fifo_asynchronous
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
# Constraints for the vendor place-and-route targets (make xilinx_impl / altera_impl)
XILINX_IMPL_XDC := $(THIS_MAKEFILE_DIRECTORY)syn/fifo_asynchronous.xdc
ALTERA_IMPL_SDC := $(THIS_MAKEFILE_DIRECTORY)syn/fifo_asynchronous.sdc
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb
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
