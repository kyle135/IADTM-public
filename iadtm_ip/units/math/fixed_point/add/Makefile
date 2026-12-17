# Author: Kyle D. Gilsdorf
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
	-rm -rf obj_dir_*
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

#------------------------------------------------------------------------------
# Standalone (non-UVM) simulation — no external library dependencies.
# Builds the adder HDL files plus the simple testbench with Verilator and runs it.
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
SIM_BIN      := obj_dir_add_sim_tb/Vadd_sim_tb

sim: $(SIM_BIN)
	./$(SIM_BIN)

$(SIM_BIN): $(SIM_HDL_FILES) $(SIM_TB_FILE)
	$(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_BUILD_JOBS) --top-module add_sim_tb \
		--Mdir $(dir $@) -o $(notdir $@) $(SIM_HDL_FILES) $(SIM_TB_FILE)

.PHONY: clean verilator_all xilinx_all questa_all sim
