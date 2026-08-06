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
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -f $(TOP_NAME)_tb *.vcd *.vvp *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir
iverilog_all: .iverilog.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

iverilog_alu_smoke: display_design_information
	$(IVERILOG) \
		-g2012 \
		-Wall \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		-s fixed_point_alu_tb \
		-o fixed_point_alu_tb.vvp \
		$(VERILOG_HDL_FILES) \
		$(THIS_MAKEFILE_DIRECTORY)/hvl/fixed_point_alu_tb.sv
	$(VVP) -n fixed_point_alu_tb.vvp

.PHONY: clean iverilog_all xilinx_all questa_all iverilog_alu_smoke
