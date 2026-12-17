# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := peripheral
UNIT_NAME  := pmod
SUB_NAME   := mic_level_demo
TOP_NAME   := mic_level_demo
FPGA_SYNTH_TOP := $(TOP_NAME)
# Board-level demo with a 50 MHz clock. Its only constraints are for the Digilent
# Basys 2 (syn/mic_level_demo_basys2.ucf), so `make xilinx_ise_synth` targets that
# board's part.
XILINX_ISE_SYNTH_PART  := xc3s100e-4-cp132
# `make xilinx_ise_bit` places and routes it with the Basys 2 UCF and writes
# .xilinx_ise_synth/mic_level_demo/mic_level_demo.bit; `make xilinx_ise_program`
# loads that into the FPGA (scan-chain index 0) over the board's USB/JTAG port.
XILINX_ISE_UCF         := $(abspath $(THIS_MAKEFILE_DIRECTORY)/syn/mic_level_demo_basys2.ucf)
XILINX_ISE_DJTG_DEVICE := Basys2
LIBRELANE_CLOCK_PORT   := i_clk
LIBRELANE_CLOCK_PERIOD := 20
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/iCESugar_microphone/inc/$(SUB_NAME)_filelist.mk)
# hvl/mic_level_demo_tb.sv is the bench (the flows append _tb to each TOPS entry).
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

# Quick bench run with Icarus Verilog (about 40 s).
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
