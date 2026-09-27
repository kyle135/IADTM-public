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

.PHONY: help clean regression sw_regression iverilog_syntax_hdl iverilog_null_compile iverilog_all iverilog_ea_all iverilog_bus_cycle_all iverilog_bus_grant_all iverilog_stack_all iverilog_gate7_all iverilog_exception_all iverilog_interrupt_all iverilog_operand_all iverilog_bus_all iverilog_muldiv_all iverilog_bcd_all iverilog_fetch_all iverilog_arbiter_all iverilog_condition_all iverilog_branch_all iverilog_control_length_all iverilog_gate7_unit_all iverilog_fetch_controller_all iverilog_instruction_prefix_all verilator_compile_for_simulation verilator_all xilinx_all questa_all

help:
	@echo "Targets:"
	@echo "  iverilog_syntax_hdl               - HDL-only syntax check (shared tools.mk recipe)"
	@echo "  iverilog_null_compile             - Alias for HDL-only syntax check"
	@echo "  iverilog_compile_for_simulation   - Compile mot_68000_tb with Icarus (shared tools.mk recipe)"
	@echo "  iverilog_all                      - Compile + run mot_68000_tb (shared tools.mk recipe)"
	@echo "  iverilog_ea_all                   - Compile + run mot_68000_ea_tb with Icarus"
	@echo "  iverilog_bus_cycle_all            - Compile + run the Gate 9 bus-state trace test"
	@echo "  iverilog_bus_grant_all            - Compile + run the /BR-/BG-/BGACK arbitration test"
	@echo "  iverilog_stack_all                - Compile + run the Gate 7 stack-sequencer test"
	@echo "  iverilog_gate7_all                - Compile + run integrated Gate 7 call/return test"
	@echo "  iverilog_exception_all            - Compile + run integrated Gate 8 exception-entry test"
	@echo "  iverilog_interrupt_all            - Compile + run integrated Gate 8 interrupt/trace test"
	@echo "  iverilog_operand_all              - Compile + run SR-immediate and CHK operand-form test"
	@echo "  iverilog_bus_all                  - Compile + run the Gate 9 system bus test"
	@echo "  iverilog_muldiv_all               - Compile + run the MUL/DIV unit test (random vs. reference)"
	@echo "  iverilog_bcd_all                  - Compile + run the exhaustive BCD unit test"
	@echo "  iverilog_fetch_all                - Compile + run bus-backed fetch test"
	@echo "  iverilog_arbiter_all              - Compile + run shared bus-arbiter test"
	@echo "  iverilog_condition_all            - Compile + run condition-code test"
	@echo "  iverilog_branch_all               - Compile + run branch-target test"
	@echo "  iverilog_control_length_all      - Compile + run Gate 7 length test"
	@echo "  iverilog_gate7_unit_all          - Run the focused Gate 7 unit regressions"
	@echo "  iverilog_fetch_controller_all    - Compile + run fetch-controller integration"
	@echo "  iverilog_instruction_prefix_all  - Compile + run prefix commit test"
	@echo "  sw_regression                     - Assemble and run the sw/ test programs (directed + functional)"
	@echo "  regression                        - The full suite: every Icarus bench, the EA bench, sw/, and Verilator"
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
iverilog_bus_cycle_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bus_cycle_tb -o mot_68000_bus_cycle_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_cycle_tb.sv
	$(VVP) -n mot_68000_bus_cycle_tb.vvp
iverilog_bus_grant_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bus_grant_tb -o mot_68000_bus_grant_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_grant_tb.sv
	$(VVP) -n mot_68000_bus_grant_tb.vvp
iverilog_stack_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_stack_tb -o mot_68000_stack_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_stack_tb.sv
	$(VVP) -n mot_68000_stack_tb.vvp
iverilog_gate7_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_gate7_tb -o mot_68000_gate7_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_gate7_tb.sv
	$(VVP) -n mot_68000_gate7_tb.vvp
iverilog_exception_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_exception_tb -o mot_68000_exception_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_exception_tb.sv
	$(VVP) -n mot_68000_exception_tb.vvp
iverilog_interrupt_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_interrupt_tb -o mot_68000_interrupt_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_interrupt_tb.sv
	$(VVP) -n mot_68000_interrupt_tb.vvp
iverilog_operand_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_operand_tb -o mot_68000_operand_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_operand_tb.sv
	$(VVP) -n mot_68000_operand_tb.vvp
iverilog_bus_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bus_tb -o mot_68000_bus_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_tb.sv
	$(VVP) -n mot_68000_bus_tb.vvp
iverilog_muldiv_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_muldiv_tb -o mot_68000_muldiv_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_muldiv_tb.sv
	$(VVP) -n mot_68000_muldiv_tb.vvp
iverilog_bcd_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bcd_tb -o mot_68000_bcd_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bcd_tb.sv
	$(VVP) -n mot_68000_bcd_tb.vvp
iverilog_fetch_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_fetch_tb -o mot_68000_fetch_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_fetch_tb.sv
	$(VVP) -n mot_68000_fetch_tb.vvp
iverilog_arbiter_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_bus_arbiter_tb -o mot_68000_bus_arbiter_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_bus_arbiter_tb.sv
	$(VVP) -n mot_68000_bus_arbiter_tb.vvp
iverilog_condition_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_condition_tb -o mot_68000_condition_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_condition_tb.sv
	$(VVP) -n mot_68000_condition_tb.vvp
iverilog_branch_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_branch_tb -o mot_68000_branch_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_branch_tb.sv
	$(VVP) -n mot_68000_branch_tb.vvp
iverilog_control_length_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_control_length_tb -o mot_68000_control_length_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_control_length_tb.sv
	$(VVP) -n mot_68000_control_length_tb.vvp
iverilog_gate7_unit_all: iverilog_all iverilog_condition_all iverilog_branch_all iverilog_control_length_all iverilog_bus_cycle_all iverilog_bus_grant_all iverilog_arbiter_all iverilog_stack_all iverilog_fetch_all iverilog_gate7_all iverilog_exception_all iverilog_interrupt_all iverilog_operand_all iverilog_bus_all iverilog_muldiv_all iverilog_bcd_all iverilog_fetch_controller_all iverilog_instruction_prefix_all
iverilog_fetch_controller_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_fetch_controller_tb -o mot_68000_fetch_controller_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_fetch_controller_tb.sv
	$(VVP) -n mot_68000_fetch_controller_tb.vvp
iverilog_instruction_prefix_all:
	$(IVERILOG) -g2012 -Wall $(addprefix -I,$(VERILOG_INCLUDE)) -s mot_68000_instruction_prefix_tb -o mot_68000_instruction_prefix_tb.vvp $(VERILOG_HDL_FILES) $(MOT_68000_HVL_DIRECTORY)/mot_68000_instruction_prefix_tb.sv
	$(VVP) -n mot_68000_instruction_prefix_tb.vvp
# Gate 10: the regression floor. One target, every check; it gates every later change.
sw_regression:
	$(MAKE) -C $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/sw regression
regression: iverilog_gate7_unit_all iverilog_ea_all sw_regression verilator_all
	@echo "[mot_68000] regression PASS"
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
