# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME    := math
UNIT_NAME  := fixed_point
SUB_NAME   := divide
TOP_NAME   := divide_sim
LIBRELANE_TOP   := divide
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir
# All six architectures against the SystemVerilog / and % operators, directed and random,
# signed and unsigned, without UVM (verilator_all builds the UVM bench).
DIVIDE_SIM_HDL := $(filter %_pkg.sv,$(VERILOG_HDL_FILES)) $(filter-out %_pkg.sv,$(VERILOG_HDL_FILES))
verilator_sim:
	$(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_BUILD_JOBS) \
		--top-module divide_sim_tb --Mdir obj_dir_divide_sim -o Vdivide_sim_tb \
		$(DIVIDE_SIM_HDL) $(THIS_MAKEFILE_DIRECTORY)hvl/divide_sim_tb.sv
	set -o pipefail; ./obj_dir_divide_sim/Vdivide_sim_tb | tee divide_sim.log
	grep -q 'All tests PASSED' divide_sim.log

# The same bench once per architecture (ONLY = 0..5), reporting each; fails if any fails.
verilator_sim_each:
	failed=; for a in 0 1 2 3 4 5; do \
		$(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_BUILD_JOBS) -GONLY=$$a \
			--top-module divide_sim_tb --Mdir obj_dir_divide_sim_$$a -o Vdivide_sim_tb \
			$(DIVIDE_SIM_HDL) $(THIS_MAKEFILE_DIRECTORY)hvl/divide_sim_tb.sv > divide_sim_build_$$a.log 2>&1 || failed="$$failed $$a(build)"; \
		./obj_dir_divide_sim_$$a/Vdivide_sim_tb > divide_sim_$$a.log 2>&1; \
		if grep -q 'All tests PASSED' divide_sim_$$a.log; then echo "[divide] ONLY=$$a PASS"; \
		else echo "[divide] ONLY=$$a FAIL"; tail -5 divide_sim_$$a.log; failed="$$failed $$a"; fi; \
	done; \
	if [ -n "$$failed" ]; then echo "[divide] failed:$$failed"; exit 1; fi
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean verilator_all verilator_sim verilator_sim_each xilinx_all questa_all
