# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := math
UNIT_NAME  := fixed_point
SUB_NAME   := multiply
TOP_NAME   := multiply
FPGA_SYNTH_TOP := $(TOP_NAME)
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir
# multiply_sim_tb: all seven architectures against `*`, D = 32 (corners + random) and
# D = 8 (every operand pair). verilator_sim_each runs it once per architecture.
MULTIPLY_SIM_HDL := $(filter %_pkg.sv,$(VERILOG_HDL_FILES)) $(filter-out %_pkg.sv,$(VERILOG_HDL_FILES))
verilator_sim:
	set -o pipefail; for d in 32 8; do \
		$(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_BUILD_JOBS) -GD=$$d \
			--top-module multiply_sim_tb --Mdir obj_dir_multiply_sim_$$d -o Vmultiply_sim_tb \
			$(MULTIPLY_SIM_HDL) $(THIS_MAKEFILE_DIRECTORY)hvl/multiply_sim_tb.sv > multiply_sim_build_$$d.log 2>&1 \
			|| { tail -20 multiply_sim_build_$$d.log; exit 1; }; \
		./obj_dir_multiply_sim_$$d/Vmultiply_sim_tb | tee multiply_sim_$$d.log; \
		grep -q 'All tests PASSED' multiply_sim_$$d.log || exit 1; \
	done

verilator_sim_each:
	failed=; for a in 0 1 2 3 4 5 6; do \
		$(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_BUILD_JOBS) -GONLY=$$a \
			--top-module multiply_sim_tb --Mdir obj_dir_multiply_sim_only_$$a -o Vmultiply_sim_tb \
			$(MULTIPLY_SIM_HDL) $(THIS_MAKEFILE_DIRECTORY)hvl/multiply_sim_tb.sv > multiply_sim_build_only_$$a.log 2>&1 || failed="$$failed $$a(build)"; \
		./obj_dir_multiply_sim_only_$$a/Vmultiply_sim_tb > multiply_sim_only_$$a.log 2>&1; \
		if grep -q 'All tests PASSED' multiply_sim_only_$$a.log; then echo "[multiply] ONLY=$$a PASS"; \
		else echo "[multiply] ONLY=$$a FAIL"; tail -5 multiply_sim_only_$$a.log; failed="$$failed $$a"; fi; \
	done; \
	if [ -n "$$failed" ]; then echo "[multiply] failed:$$failed"; exit 1; fi
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean verilator_all verilator_sim verilator_sim_each xilinx_all questa_all
