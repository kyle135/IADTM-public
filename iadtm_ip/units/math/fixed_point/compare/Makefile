# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := math
UNIT_NAME  := fixed_point
SUB_NAME   := compare
TOP_NAME   := compare
FPGA_SYNTH_TOP := $(TOP_NAME)
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -f $(TOP_NAME)_tb *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

#------------------------------------------------------------------------------
# Standalone (non-UVM) simulation — no external library dependencies.
# subtraction_compare instantiates block_carry_look_ahead_add, so the adder
# HDL files are included in the compile list.
#------------------------------------------------------------------------------
ADD_HDL := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../add/hdl)

SIM_HDL_FILES := \
	$(ADD_HDL)/block_carry_look_ahead_add.sv \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/behavioral_compare.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/subtraction_compare.sv) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hdl/parallel_prefix_compare.sv)

SIM_TB_FILE := $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/compare_sim_tb.sv)
SIM_BIN     := obj_dir_compare_sim_tb/Vcompare_sim_tb

sim: $(SIM_BIN)
	./$(SIM_BIN)

$(SIM_BIN): $(SIM_HDL_FILES) $(SIM_TB_FILE)
	$(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_BUILD_JOBS) --top-module compare_sim_tb \
		--Mdir $(dir $@) -o $(notdir $@) $(SIM_HDL_FILES) $(SIM_TB_FILE)

.PHONY: clean verilator_all xilinx_all questa_all sim
