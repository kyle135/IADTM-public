# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := math
UNIT_NAME  := floating_point
SUB_NAME   := add_subtract
TOP_NAME   := floating_point_add_subtract
FPGA_SYNTH_TOP := $(TOP_NAME)
# The directed bench uses no DPI, so the Verilator build skips the shared
# fixed_point C model that the filelist adds (it does not compile on its own).
VERILATOR_EXTRA_SRCS :=
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
# Packages first: math_common_pkg sorts after the sources that import it.
VERILOG_HDL_FILES := $(filter %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES))) \
                     $(filter-out %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES)))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all
