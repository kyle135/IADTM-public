# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := fifo
UNIT_NAME  := fifo_synchronous
# Memory is inferred inside simple_dual_port_memory; keep it as a primitive
# rather than expanding every bit to a flip-flop.
# TB module is fifo_synchronous_uvm_tb in hvl/fifo_synchronous_uvm_tb.sv;
# DUT remains fifo_synchronous (instantiated by the TB).
TOP_NAME   := fifo_synchronous_uvm
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
# LibreLane stores the data in four SRAM macros; as flip-flops the default 1024 x 32 is 32,768
# of them and does not get through timing repair. The macros read on the falling clock edge,
# which leaves half a period for the read data, so the period is simple_dual_port_memory's.
SKY130_SRAM_NAME         := sky130_sram_1kbyte_1rw1r_32x256_8
LIBRELANE_SLANG_OPTS     := -D SKY130_SRAM
LIBRELANE_CLOCK_PERIOD   := 18
# The macros' views, placement and power
LIBRELANE_CONFIG_FILE    := $(THIS_MAKEFILE_DIRECTORY)syn/librelane.json
LIBRELANE_REQUIRED_CELLS := $(SKY130_SRAM_NAME)=4
include $(abspath $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/inc/sky130_sram_lib.mk)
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
