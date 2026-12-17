# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := peripheral
UNIT_NAME  := pmod
SUB_NAME   := iCESugar_ethernet
TOP_NAME   := eth10_zedboard
FPGA_SYNTH_TOP := $(TOP_NAME)
# ZedBoard (Zynq-7000) only: 10BASE-T from FPGA pins through the iCESugar
# PMOD-Ethernet (jack and magnetics, no PHY) in JB.
# `make xilinx_bit` builds it with Vivado, `make xilinx_program` loads it over JTAG.
XILINX_SYNTH_PART      := xc7z020clg484-1
XILINX_IMPL_TOP        := eth10_zedboard
XILINX_IMPL_PART       := xc7z020clg484-1
XILINX_IMPL_XDC        := $(abspath $(THIS_MAKEFILE_DIRECTORY)/syn/eth10_zedboard.xdc)
LIBRELANE_CLOCK_PORT   := i_clk_100
LIBRELANE_CLOCK_PERIOD := 10
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)
# hvl/eth10_zedboard_tb.sv is the bench (the flows append _tb to each TOPS entry).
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
