# Author: Kyle D. Gilsdorf
PYTHON   ?= python3
OUT_DIR  ?= out
HEX_OUT  ?= $(OUT_DIR)/test_rom.hex
BIN_OUT  ?= $(OUT_DIR)/test_rom.bin

# Verilator builds each bench into the directory of its executable (obj_dir_*
# here, which git ignores); the executable takes the benches' plusargs directly.
VERILATOR      ?= $(firstword $(wildcard /NAS/tools/verilator/5.052/bin/verilator) $(shell which verilator 2>/dev/null))
VERILATOR_JOBS ?= $(shell nproc 2>/dev/null || echo 4)

THIS_DIR  := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
REG_BIN    ?= $(THIS_DIR)obj_dir_regression/Vmos_6502_regression_tb
KLAUS_BIN  ?= $(THIS_DIR)obj_dir_klaus/Vmos_6502_klaus_tb
ALU_BIN    ?= $(THIS_DIR)obj_dir_alu/Vmos_6502_alu_tb
TWOA03_BIN ?= $(THIS_DIR)obj_dir_2a03_decimal/Vmos_6502_2a03_decimal_tb
IR_BIN     ?= $(THIS_DIR)obj_dir_ir/Vmos_6502_instruction_register_tb
ADDR_BIN   ?= $(THIS_DIR)obj_dir_addr/Vmos_6502_address_unit_tb
BUS_BIN    ?= $(THIS_DIR)obj_dir_bus/Vmos_6502_bus_interface_tb
CTRL_BIN   ?= $(THIS_DIR)obj_dir_ctrl/Vmos_6502_control_unit_tb
INT_BIN    ?= $(THIS_DIR)obj_dir_integration/Vmos_6502_integration_tb
CYCLE_BIN  ?= $(THIS_DIR)obj_dir_bus_cycle/Vmos_6502_bus_cycle_tb
SO_BIN     ?= $(THIS_DIR)obj_dir_so/Vmos_6502_so_tb
RMW_READ_BIN ?= $(THIS_DIR)obj_dir_rmw_read/Vmos_6502_rmw_read_tb
TIMING_BIN ?= $(THIS_DIR)obj_dir_timing/Vmos_6502_timing_tb

MATH_HDL  := $(abspath $(THIS_DIR)../../../math/fixed_point)
MATH_PKG  := $(abspath $(THIS_DIR)../../../math/hdl/math_common_pkg.sv)
CPU_HDL   := $(abspath $(THIS_DIR)../hdl)
CPU_HVL   := $(abspath $(THIS_DIR)../hvl)

# Math sub-blocks required by mos_6502_alu.sv
MATH_HDL_FILES := \
	$(MATH_PKG) \
	$(MATH_HDL)/add/hdl/*.sv \
	$(MATH_HDL)/shift_rotate/hdl/*.sv \
	$(MATH_HDL)/hdl/fixed_point_add_subtract.sv \
	$(MATH_HDL)/hdl/fixed_point_shift_rotate.sv

# $(call vl_build,<top module>,<executable>,<sources>)
vl_build = $(VERILATOR) --binary --timing -sv -Wno-fatal -j $(VERILATOR_JOBS) \
	--top-module $(1) --Mdir $(dir $(2)) -o $(notdir $(2)) $(3)

.PHONY: all rom regression_compile regression klaus_compile klaus_test alu_test_compile alu_test \
	twoa03_decimal_test_compile twoa03_decimal_test \
	ir_test_compile ir_test addr_test_compile addr_test bus_test_compile bus_test \
	control_test_compile control_test integration_test_compile integration_test \
	bus_cycle_test_compile bus_cycle_test so_test_compile so_test rmw_read_test_compile rmw_read_test timing_test_compile timing_test baseline_unit_tests clean

all: rom

rom:
	$(PYTHON) build_test_rom.py --hex-out $(HEX_OUT) --bin-out $(BIN_OUT)

regression_compile:
	$(call vl_build,mos_6502_regression_tb,$(REG_BIN),\
	  $(MATH_PKG) \
	  $(MATH_HDL)/add/hdl/*.sv \
	  $(MATH_HDL)/compare/hdl/*.sv \
	  $(MATH_HDL)/shift_rotate/hdl/*.sv \
	  $(MATH_HDL)/hdl/fixed_point_add_subtract.sv \
	  $(MATH_HDL)/hdl/fixed_point_compare.sv \
	  $(MATH_HDL)/hdl/fixed_point_shift_rotate.sv \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_regression_tb.sv)

regression: regression_compile
	$(PYTHON) run_regression.py

klaus_compile:
	$(call vl_build,mos_6502_klaus_tb,$(KLAUS_BIN),\
	  $(MATH_PKG) \
	  $(MATH_HDL)/add/hdl/*.sv \
	  $(MATH_HDL)/compare/hdl/*.sv \
	  $(MATH_HDL)/shift_rotate/hdl/*.sv \
	  $(MATH_HDL)/hdl/fixed_point_add_subtract.sv \
	  $(MATH_HDL)/hdl/fixed_point_compare.sv \
	  $(MATH_HDL)/hdl/fixed_point_shift_rotate.sv \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_klaus_tb.sv)

klaus_test: klaus_compile
	@echo "Usage: $(PYTHON) run_klaus.py --rom-bin /path/to/6502_functional_test.bin"

alu_test_compile:
	$(call vl_build,mos_6502_alu_tb,$(ALU_BIN),\
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/mos_6502_alu.sv \
	  $(CPU_HVL)/mos_6502_alu_tb.sv)

alu_test: alu_test_compile
	$(ALU_BIN)

twoa03_decimal_test_compile:
	$(call vl_build,mos_6502_2a03_decimal_tb,$(TWOA03_BIN),\
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_2a03_decimal_tb.sv)

twoa03_decimal_test: twoa03_decimal_test_compile
	$(TWOA03_BIN)

ir_test_compile:
	$(call vl_build,mos_6502_instruction_register_tb,$(IR_BIN),\
	  $(CPU_HDL)/mos_6502_instruction_register.sv \
	  $(CPU_HVL)/mos_6502_instruction_register_tb.sv)

ir_test: ir_test_compile
	$(IR_BIN)

addr_test_compile:
	$(call vl_build,mos_6502_address_unit_tb,$(ADDR_BIN),\
	  $(CPU_HDL)/mos_6502_address_unit.sv \
	  $(CPU_HVL)/mos_6502_address_unit_tb.sv)

addr_test: addr_test_compile
	$(ADDR_BIN)

bus_test_compile:
	$(call vl_build,mos_6502_bus_interface_tb,$(BUS_BIN),\
	  $(CPU_HDL)/mos_6502_bus_interface.sv \
	  $(CPU_HVL)/mos_6502_bus_interface_tb.sv)

bus_test: bus_test_compile
	$(BUS_BIN)

control_test_compile:
	$(call vl_build,mos_6502_control_unit_tb,$(CTRL_BIN),\
	  $(CPU_HDL)/mos_6502_control_unit.sv \
	  $(CPU_HVL)/mos_6502_control_unit_tb.sv)

control_test: control_test_compile
	$(CTRL_BIN)

integration_test_compile:
	$(call vl_build,mos_6502_integration_tb,$(INT_BIN),\
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_integration_tb.sv)

integration_test: integration_test_compile
	$(INT_BIN)

bus_cycle_test_compile:
	$(call vl_build,mos_6502_bus_cycle_tb,$(CYCLE_BIN),\
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_bus_cycle_tb.sv)

bus_cycle_test: bus_cycle_test_compile
	$(CYCLE_BIN)

so_test_compile:
	$(call vl_build,mos_6502_so_tb,$(SO_BIN),\
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_so_tb.sv)

so_test: so_test_compile
	$(SO_BIN)

# BUG-064: ROL abs / ROL abs,X on a register whose read has a side effect.
rmw_read_test_compile:
	$(call vl_build,mos_6502_rmw_read_tb,$(RMW_READ_BIN),\
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_rmw_read_tb.sv)

rmw_read_test: rmw_read_test_compile
	$(RMW_READ_BIN)

# NES Gate Y: cycle counts, the pushed B flag, interrupt polling and hijack, against the
# documented NMOS behaviour (the Gate X ROMs check these only from software).
timing_test_compile:
	$(call vl_build,mos_6502_timing_tb,$(TIMING_BIN),\
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_timing_tb.sv)

timing_test: timing_test_compile
	$(TIMING_BIN)

baseline_unit_tests: alu_test ir_test addr_test bus_test control_test

clean:
	rm -rf $(OUT_DIR) $(THIS_DIR)obj_dir_*
