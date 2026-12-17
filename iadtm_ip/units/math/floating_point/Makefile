# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := math
UNIT_NAME  := floating_point
TOP_NAME   := floating_point
# This umbrella runs only its directed floating_point_tb (each sub-unit's UVM bench runs in its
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
VERILOG_HVL_FILES := $(THIS_MAKEFILE_DIRECTORY)hvl/floating_point_tb.sv
clean:
	-rm -f $(TOP_NAME)_tb *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir obj_dir_*
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp


# host_check: every sub-unit at D = 32 and D = 64 against the host's IEEE 754 arithmetic
# in all four rounding modes (tools/host_check/fp_host_check.cpp), HOST_CHECK_N operand pairs.
HOST_CHECK_N   ?= 1000000
HOST_CHECK_DIR := obj_dir_host_check
host_check:
	$(VERILATOR) --cc --exe --build -O2 -j $(VERILATOR_BUILD_JOBS) -Wno-fatal -Wno-lint -Wno-style \
		--top-module fp_host_check_top --Mdir $(HOST_CHECK_DIR) -CFLAGS "-O2 -frounding-math" \
		$(addprefix -I,$(VERILOG_INCLUDE)) $(VERILOG_HDL_FILES) \
		$(THIS_MAKEFILE_DIRECTORY)tools/host_check/fp_host_check_top.sv \
		$(abspath $(THIS_MAKEFILE_DIRECTORY)tools/host_check/fp_host_check.cpp) -o fp_host_check
	./$(HOST_CHECK_DIR)/fp_host_check $(HOST_CHECK_N)

.PHONY: clean verilator_all xilinx_all questa_all host_check
