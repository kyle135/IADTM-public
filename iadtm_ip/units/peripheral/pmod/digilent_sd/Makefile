# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := peripheral
UNIT_NAME  := pmod
SUB_NAME   := digilent_sd
TOP_NAME   := sd_zedboard
FPGA_SYNTH_TOP := $(TOP_NAME)
# Board-level test for the ZedBoard (Zynq-7000): a Digilent PmodSD on JC, a Sipeed
# PMOD-DTx2 on JA. The top is sipeed_sd_reader's sd_zedboard (the same build reads both).
# `make xilinx_bit` builds it with Vivado, `make xilinx_program` loads it over JTAG.
XILINX_SYNTH_PART      := xc7z020clg484-1
XILINX_IMPL_TOP        := sd_zedboard
XILINX_IMPL_PART       := xc7z020clg484-1
XILINX_IMPL_XDC        := $(abspath $(THIS_MAKEFILE_DIRECTORY)/syn/sd_zedboard_pmodsd.xdc)
# `make xilinx_bit ILA=1`: add a logic analyser (ILA) on sd_zedboard's r_dbg_* taps, read
# over JTAG with iadtm_ip/tools/run_xilinx_ila.tcl (see README).
ifeq ($(ILA),1)
export XILINX_IMPL_DEBUG_TCL := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../sipeed_sd_reader/syn/sd_zedboard_debug.tcl)
endif
LIBRELANE_CLOCK_PORT   := i_clk_100
LIBRELANE_CLOCK_PERIOD := 10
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
