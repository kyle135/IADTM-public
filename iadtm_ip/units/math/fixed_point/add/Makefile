SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := math
UNIT_NAME  := fixed_point
SUB_NAME   := add
TOP_NAME   := add
FPGA_SYNTH_TOP := $(TOP_NAME) carry_look_ahead_generator
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)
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

#------------------------------------------------------------------------------
# Standalone (non-UVM) simulation — no external library dependencies.
# Compiles all 7 adder HDL files plus the simple testbench and runs vvp.
#------------------------------------------------------------------------------
SIM_HDL_FILES := \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/half_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/full_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/reduced_full_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/ripple_carry_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/carry_look_ahead_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/carry_look_ahead_generator.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/block_carry_look_ahead_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/carry_skip_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/carry_save_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/carry_select_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/kogge_stone_add.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/brent_kung_add.sv)

SIM_TB_FILE  := $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/add_sim_tb.sv)
SIM_VVP      := add_sim_tb.vvp

sim: $(SIM_VVP)
	$(VVP) -n $(SIM_VVP)

$(SIM_VVP): $(SIM_HDL_FILES) $(SIM_TB_FILE)
	$(IVERILOG) -g2012 -Wall -s add_sim_tb -o $@ $(SIM_HDL_FILES) $(SIM_TB_FILE)

.PHONY: clean iverilog_all xilinx_all questa_all sim
