# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := peripheral
UNIT_NAME  := pmod
SUB_NAME   := iCESugar_usbhost
# The bench is for the host port, usbh_hid_host; the board top is usbhost_zedboard.
TOP_NAME   := usbh_hid_host
FPGA_SYNTH_TOP := usbhost_zedboard
# ZedBoard (Zynq-7000) only: a USB 1.1 host in the fabric for HID devices, through the
# MuseLab/iCESugar PMOD-USBHOST (two USB-A sockets, no USB chip) in JC.
# `make xilinx_bit` builds it with Vivado, `make xilinx_program` loads it over JTAG.
XILINX_SYNTH_PART      := xc7z020clg484-1
XILINX_IMPL_TOP        := usbhost_zedboard
XILINX_IMPL_PART       := xc7z020clg484-1
XILINX_IMPL_XDC        := $(abspath $(THIS_MAKEFILE_DIRECTORY)/syn/usbhost_zedboard.xdc)
# `make xilinx_bit ILA=1`: add a logic analyser on the r_dbg_* taps, read over JTAG with
# iadtm_ip/tools/run_xilinx_ila.tcl.
ifeq ($(ILA),1)
export XILINX_IMPL_DEBUG_TCL := $(abspath $(THIS_MAKEFILE_DIRECTORY)/syn/usbhost_zedboard_debug.tcl)
endif
LIBRELANE_CLOCK_PORT   := i_clk_100
LIBRELANE_CLOCK_PERIOD := 10
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)
# hvl/usbh_hid_host_tb.sv is the bench (the flows append _tb to each TOPS entry).
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

# Bench run with Icarus Verilog.
iverilog_all:
	iverilog -g2012 -o $(TOP_NAME)_tb.vvp -s $(TOP_NAME)_tb \
		$(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)
	vvp -n $(TOP_NAME)_tb.vvp | tee $(TOP_NAME)_iverilog_sim.log
	grep -q "SIMULATION PASS" $(TOP_NAME)_iverilog_sim.log

clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb $(TOP_NAME)_tb.vvp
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
.PHONY: clean iverilog_all verilator_all xilinx_all questa_all
