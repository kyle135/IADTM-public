# Author: Kyle D. Gilsdorf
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

# The six wrapper-level UVM benches (VER-053). Each wrapper's bench reuses its sub-unit's
# UVM environment (or this unit's, for add_subtract and count_leading); FP_UVM_<w> lists
# that interface and package. One build at a time at -O0: a UVM build at -O2 with parallel
# jobs needs more than 8 GB. A wrapper bench passes only on "SIMULATION PASS" with no UVM
# errors.
FP_DIR := $(THIS_MAKEFILE_DIRECTORY)
FP_UVM_WRAPPERS     := add_subtract count_leading compare divide multiply shift_rotate
FP_UVM_add_subtract := $(FP_DIR)hvl/interface/src/fixed_point_add_subtract_interface.sv $(FP_DIR)hvl/fixed_point_add_subtract_hdl_pkg.sv
FP_UVM_count_leading:= $(FP_DIR)hvl/interface/src/fixed_point_count_leading_interface.sv $(FP_DIR)hvl/fixed_point_count_leading_hdl_pkg.sv
FP_UVM_compare      := $(FP_DIR)compare/hvl/interface/src/compare_interface.sv $(FP_DIR)compare/hvl/compare_hdl_pkg.sv
FP_UVM_divide       := $(FP_DIR)divide/hvl/interface/src/divide_interface.sv $(FP_DIR)divide/hvl/divide_hdl_pkg.sv
FP_UVM_multiply     := $(FP_DIR)multiply/hvl/interface/src/multiply_interface.sv $(FP_DIR)multiply/hvl/multiply_hdl_pkg.sv
FP_UVM_shift_rotate := $(FP_DIR)shift_rotate/hvl/interface/src/shift_rotate_interface.sv $(FP_DIR)shift_rotate/hvl/shift_rotate_hdl_pkg.sv
FP_UVM_INC := $(FP_DIR)hvl $(foreach d,compare divide multiply shift_rotate,$(FP_DIR)$(d)/hvl $(FP_DIR)$(d)/hvl/interface/src)
FP_UVM_ONLY ?= $(FP_UVM_WRAPPERS)

verilator_uvm:
	@test -f $(UVM_SRC)/uvm_pkg.sv || { echo "[fixed_point] no UVM library at UVM_SRC=$(UVM_SRC)" 1>&2; exit 1; }
	failed=; for w in $(FP_UVM_ONLY); do \
		case $$w in \
		add_subtract) hvl="$(FP_UVM_add_subtract)";; count_leading) hvl="$(FP_UVM_count_leading)";; \
		compare) hvl="$(FP_UVM_compare)";; divide) hvl="$(FP_UVM_divide)";; \
		multiply) hvl="$(FP_UVM_multiply)";; shift_rotate) hvl="$(FP_UVM_shift_rotate)";; esac; \
		echo "[fixed_point] building fixed_point_$${w}_tb"; \
		$(VERILATOR) --binary --timing -sv -Wno-fatal -Wno-lint -Wno-style -j 1 -CFLAGS -O0 \
			-CFLAGS "$(addprefix -I,$(ALL_C_INCLUDE))" -I$(UVM_SRC) $(addprefix -I,$(VERILOG_INCLUDE) $(FP_UVM_INC)) \
			-DUVM_NO_DPI --top-module fixed_point_$${w}_tb --Mdir obj_dir_uvm_$$w -o V \
			$(UVM_SRC)/uvm_pkg.sv $(VERILOG_HDL_FILES) $$hvl $(FP_DIR)hvl/fixed_point_$${w}_tb.sv $(ALL_C_FILES) \
			> fixed_point_$${w}_uvm_build.log 2>&1 || { tail -20 fixed_point_$${w}_uvm_build.log; failed="$$failed $$w(build)"; continue; }; \
		./obj_dir_uvm_$$w/V > fixed_point_$${w}_uvm.log 2>&1; \
		grep -E "UVM_(ERROR|FATAL) :|SIMULATION" fixed_point_$${w}_uvm.log; \
		if grep -q "SIMULATION PASS" fixed_point_$${w}_uvm.log && ! grep -qE "UVM_(ERROR|FATAL) *: *[1-9]" fixed_point_$${w}_uvm.log; \
		then echo "[fixed_point] $$w PASS"; else echo "[fixed_point] $$w FAIL"; failed="$$failed $$w"; fi; \
	done; \
	if [ -n "$$failed" ]; then echo "[fixed_point] UVM wrapper benches failed:$$failed" 1>&2; exit 1; fi; \
	echo "[fixed_point] all UVM wrapper benches PASS"
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp


.PHONY: clean verilator_all verilator_uvm xilinx_all questa_all
