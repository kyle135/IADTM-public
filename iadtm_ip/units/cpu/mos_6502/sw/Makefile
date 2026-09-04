PYTHON   ?= python3
OUT_DIR  ?= out
HEX_OUT  ?= $(OUT_DIR)/test_rom.hex
BIN_OUT  ?= $(OUT_DIR)/test_rom.bin
REG_BIN  ?= /tmp/mos6502_regression_tb.out
KLAUS_BIN ?= /tmp/mos6502_klaus_tb.out
ALU_BIN  ?= /tmp/mos6502_alu_tb.out
TWOA03_BIN ?= /tmp/mos6502_2a03_decimal_tb.out
IR_BIN   ?= /tmp/mos6502_ir_tb.out
ADDR_BIN ?= /tmp/mos6502_addr_tb.out
BUS_BIN  ?= /tmp/mos6502_bus_tb.out
CTRL_BIN ?= /tmp/mos6502_ctrl_tb.out
INT_BIN  ?= /tmp/mos6502_integration_tb.out
CYCLE_BIN ?= /tmp/mos6502_bus_cycle_tb.out

THIS_DIR  := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
MATH_HDL  := $(abspath $(THIS_DIR)../../../math/fixed_point)
CPU_HDL   := $(abspath $(THIS_DIR)../hdl)
CPU_HVL   := $(abspath $(THIS_DIR)../hvl)

# Math sub-blocks required by mos_6502_alu.sv
MATH_HDL_FILES := \
	$(MATH_HDL)/add/hdl/*.sv \
	$(MATH_HDL)/shift_rotate/hdl/*.sv \
	$(MATH_HDL)/hdl/fixed_point_add_subtract.sv \
	$(MATH_HDL)/hdl/fixed_point_shift_rotate.sv

.PHONY: all rom regression_compile regression klaus_compile klaus_test alu_test_compile alu_test \
	twoa03_decimal_test_compile twoa03_decimal_test \
	ir_test_compile ir_test addr_test_compile addr_test bus_test_compile bus_test \
	control_test_compile control_test integration_test_compile integration_test \
	bus_cycle_test_compile bus_cycle_test baseline_unit_tests clean

all: rom

rom:
	$(PYTHON) build_test_rom.py --hex-out $(HEX_OUT) --bin-out $(BIN_OUT)

regression_compile:
	iverilog -g2012 \
	  $(MATH_HDL)/add/hdl/*.sv \
	  $(MATH_HDL)/compare/hdl/*.sv \
	  $(MATH_HDL)/shift_rotate/hdl/*.sv \
	  $(MATH_HDL)/hdl/fixed_point_add_subtract.sv \
	  $(MATH_HDL)/hdl/fixed_point_compare.sv \
	  $(MATH_HDL)/hdl/fixed_point_shift_rotate.sv \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_regression_tb.sv \
	  -o $(REG_BIN)

regression: regression_compile
	$(PYTHON) run_regression.py

klaus_compile:
	iverilog -g2012 \
	  $(MATH_HDL)/add/hdl/*.sv \
	  $(MATH_HDL)/compare/hdl/*.sv \
	  $(MATH_HDL)/shift_rotate/hdl/*.sv \
	  $(MATH_HDL)/hdl/fixed_point_add_subtract.sv \
	  $(MATH_HDL)/hdl/fixed_point_compare.sv \
	  $(MATH_HDL)/hdl/fixed_point_shift_rotate.sv \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_klaus_tb.sv \
	  -o $(KLAUS_BIN)

klaus_test: klaus_compile
	@echo "Usage: $(PYTHON) run_klaus.py --rom-bin /path/to/6502_functional_test.bin"

alu_test_compile:
	iverilog -g2012 \
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/mos_6502_alu.sv \
	  $(CPU_HVL)/mos_6502_alu_tb.sv \
	  -o $(ALU_BIN)

alu_test: alu_test_compile
	vvp $(ALU_BIN)

twoa03_decimal_test_compile:
	iverilog -g2012 \
	  -s mos_6502_2a03_decimal_tb \
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_2a03_decimal_tb.sv \
	  -o $(TWOA03_BIN)

twoa03_decimal_test: twoa03_decimal_test_compile
	vvp $(TWOA03_BIN)

ir_test_compile:
	iverilog -g2012 \
	  $(CPU_HDL)/mos_6502_instruction_register.sv \
	  $(CPU_HVL)/mos_6502_instruction_register_tb.sv \
	  -o $(IR_BIN)

ir_test: ir_test_compile
	vvp $(IR_BIN)

addr_test_compile:
	iverilog -g2012 \
	  $(CPU_HDL)/mos_6502_address_unit.sv \
	  $(CPU_HVL)/mos_6502_address_unit_tb.sv \
	  -o $(ADDR_BIN)

addr_test: addr_test_compile
	vvp $(ADDR_BIN)

bus_test_compile:
	iverilog -g2012 \
	  $(CPU_HDL)/mos_6502_bus_interface.sv \
	  $(CPU_HVL)/mos_6502_bus_interface_tb.sv \
	  -o $(BUS_BIN)

bus_test: bus_test_compile
	vvp $(BUS_BIN)

control_test_compile:
	iverilog -g2012 \
	  $(CPU_HDL)/mos_6502_control_unit.sv \
	  $(CPU_HVL)/mos_6502_control_unit_tb.sv \
	  -o $(CTRL_BIN)

control_test: control_test_compile
	vvp $(CTRL_BIN)

integration_test_compile:
	iverilog -g2012 \
	  -s mos_6502_integration_tb \
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_integration_tb.sv \
	  -o $(INT_BIN)

integration_test: integration_test_compile
	vvp $(INT_BIN)

bus_cycle_test_compile:
	iverilog -g2012 \
	  -s mos_6502_bus_cycle_tb \
	  $(MATH_HDL_FILES) \
	  $(CPU_HDL)/*.sv \
	  $(CPU_HVL)/mos_6502_bus_cycle_tb.sv \
	  -o $(CYCLE_BIN)

bus_cycle_test: bus_cycle_test_compile
	vvp $(CYCLE_BIN)

baseline_unit_tests: alu_test ir_test addr_test bus_test control_test

clean:
	rm -rf $(OUT_DIR)
