#------------------------------------------------------------------------------
# MOT_68000 build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

IP_NAME      := cpu
UNIT_NAME    := mot_68000
TOP_NAME     := mot_68000
LIBRELANE_CLOCK_PORT := i_clk

include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(MAKEFILE_DIRECTORY)/inc/mot_68000_filelist.mk)

TOPS := $(sort $(MOT_68000_TOPS))
VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq,$(ALL_VERILOG_HVL_FILES))

.PHONY: help clean iverilog_syntax_hdl iverilog_null_compile iverilog_all iverilog_ea_all verilator_compile_for_simulation verilator_all xilinx_all questa_all

help:
	@echo "Targets:"
	@echo "  iverilog_syntax_hdl               - HDL-only syntax check (shared tools.mk recipe)"
	@echo "  iverilog_null_compile             - Alias for HDL-only syntax check"
	@echo "  iverilog_compile_for_simulation   - Compile mot_68000_tb with Icarus (shared tools.mk recipe)"
	@echo "  iverilog_all                      - Compile + run mot_68000_tb (shared tools.mk recipe)"
	@echo "  iverilog_ea_all                   - Compile + run mot_68000_ea_tb with Icarus"
	@echo "  verilator_compile_for_simulation  - Compile mot_68000_tb with Verilator (shared tools.mk recipe)"
	@echo "  verilator_all                     - Compile + run mot_68000_tb with Verilator (shared tools.mk recipe)"
	@echo "  xilinx_all                        - Xilinx xsim target (shared tools.mk recipe)"
	@echo "  questa_all                        - Questa target (shared tools.mk recipe)"
	@echo "  clean                             - Remove generated build artifacts"

iverilog_syntax_hdl: .iverilog.lint.timestamp
iverilog_null_compile: iverilog_syntax_hdl
iverilog_all: .iverilog.simulate.timestamp
iverilog_ea_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_ea_tb -o mot_68000_ea_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_ea_tb.sv
	$(VVP) -n mot_68000_ea_tb.vvp
verilator_compile_for_simulation: .verilator.compile.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vvp
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f *.simv *.simv.daidir ucli.key vc_hdrs.h novas.* verdiLog
	-rm -rf obj_dir obj_dir_*
