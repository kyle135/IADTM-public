# Author: Kyle D. Gilsdorf
SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME := fixed_point
UNIT_NAME := trigonometric
TOP_NAME := trigonometric
# The combinational trigonometric needs about 300 ns at sky130's slow corner
LIBRELANE_TOP := trigonometric_sequential
LIBRELANE_CLOCK_PORT := i_clk
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/math/fixed_point/trigonometric/inc/trigonometric_filelist.mk)
TOPS := $(TOP_NAME) trigonometric_sequential
VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
# Packages first: math_common_pkg sorts after the sources that import it.
VERILOG_HDL_FILES := $(filter %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES))) \
                     $(filter-out %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES)))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

clean:
	-rm -rf obj_dir_*
	-rm -f *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir work

verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

.PHONY: clean verilator_all xilinx_all questa_all