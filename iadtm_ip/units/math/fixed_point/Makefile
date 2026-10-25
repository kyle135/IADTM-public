SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := math
UNIT_NAME  := fixed_point
# The fixed_point umbrella has multiple top-level wrappers (add_subtract,
# compare, count_leading_*, divide, multiply, shift_rotate). For the survey
# row, pick fixed_point_alu as the canonical synth top.
TOP_NAME   := fixed_point_alu
LIBRELANE_TOP   := fixed_point_alu
# This umbrella runs only its directed fixed_point_alu_tb (each sub-unit's UVM bench runs in its
# own directory), so the Verilator build needs neither UVM nor the C models.
VERILATOR_USE_UVM    := 0
VERILATOR_EXTRA_SRCS :=
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
# Packages first: math_common_pkg sorts after the sources that import it.
VERILOG_HDL_FILES := $(filter %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES))) \
                     $(filter-out %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES)))
VERILOG_HVL_FILES := $(THIS_MAKEFILE_DIRECTORY)hvl/fixed_point_alu_tb.sv
clean:
	-rm -f $(TOP_NAME)_tb *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir obj_dir_*
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp


.PHONY: clean verilator_all xilinx_all questa_all
