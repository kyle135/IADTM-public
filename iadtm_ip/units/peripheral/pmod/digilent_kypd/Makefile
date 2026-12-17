# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := peripheral
UNIT_NAME  := pmod
SUB_NAME   := digilent_kypd
TOP_NAME   := kypd_demo
FPGA_SYNTH_TOP := $(TOP_NAME)
# Board-level demo with a 50 MHz mclk. Its only constraints are for the Digilent
# Basys 2 (syn/kypd_demo_basys2.ucf), so `make xilinx_ise_synth` targets that board's part.
XILINX_ISE_SYNTH_PART  := xc3s100e-4-cp132
# ZedBoard (Zynq-7000) test, kypd_zedboard: the module plugged straight into JA.
# `make xilinx_bit` builds it with Vivado, `make xilinx_program` loads it over JTAG.
XILINX_IMPL_TOP        := kypd_zedboard
XILINX_IMPL_PART       := xc7z020clg484-1
XILINX_IMPL_XDC        := $(abspath $(THIS_MAKEFILE_DIRECTORY)/syn/kypd_zedboard.xdc)
LIBRELANE_CLOCK_PORT   := mclk
LIBRELANE_CLOCK_PERIOD := 20
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)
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
