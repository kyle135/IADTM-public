SHELL := /bin/bash

MOS_HDL  := ../mos_6502/hdl

help:
	@echo "Targets: gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9 gate3_check gate3_smoke gate3_regression gate3_klaus_compile gates"

gate1:
	iverilog -g2012 -s huc_6280_regs_tb -o /tmp/huc_6280_regs_tb.vvp \
		hdl/huc_6280_regs.sv hvl/huc_6280_regs_tb.sv
	vvp /tmp/huc_6280_regs_tb.vvp

gate2:
	iverilog -g2012 -s huc_6280_decode_tb -o /tmp/huc_6280_decode_tb.vvp \
		$(MOS_HDL)/mos_6502_decoder.sv hdl/huc_6280_decoder.sv \
		hvl/huc_6280_decode_tb.sv
	vvp /tmp/huc_6280_decode_tb.vvp

gate3_check:
	iverilog -g2012 -s huc6280 -o /tmp/huc6280_gate3.vvp \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv hdl/huc6280.sv

gate3_smoke:
	iverilog -g2012 -s huc6280_baseline_tb -o /tmp/huc6280_baseline_tb.vvp \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc6280_baseline_tb.sv
	vvp /tmp/huc6280_baseline_tb.vvp

gate3_regression_compile:
	iverilog -g2012 -s huc_6280_regression_tb -o /tmp/huc6280_regression_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_regression_tb.sv

gate3_regression: gate3_regression_compile
	python3 ../mos_6502/sw/run_regression.py --no-compile \
		--sim-bin /tmp/huc6280_regression_tb.out \
		--reset-vector 0xFFFE \
		--brk-vector 0xFFF6 \
		--exclude jmp_ind_page_wrap

gate3: gate3_check gate3_smoke gate3_regression

gate3_klaus_compile:
	iverilog -g2012 -s huc_6280_klaus_tb -o /tmp/huc6280_klaus_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_klaus_tb.sv

gate4:
	iverilog -g2012 -s huc_6280_gate4_tb -o /tmp/huc6280_gate4_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_gate4_tb.sv
	vvp /tmp/huc6280_gate4_tb.out

gate5:
	iverilog -g2012 -s huc_6280_gate5_tb -o /tmp/huc6280_gate5_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_gate5_tb.sv
	vvp /tmp/huc6280_gate5_tb.out

gate6:
	iverilog -g2012 -s huc_6280_gate6_tb -o /tmp/huc6280_gate6_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_gate6_tb.sv
	vvp /tmp/huc6280_gate6_tb.out

gate7_mmu:
	iverilog -g2012 -s huc_6280_mmu_tb -o /tmp/huc6280_mmu_tb.out \
		hdl/huc_6280_mmu.sv hvl/huc_6280_mmu_tb.sv
	vvp /tmp/huc6280_mmu_tb.out

gate7_integration:
	iverilog -g2012 -s huc_6280_gate7_tb -o /tmp/huc6280_gate7_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hdl/huc_6280_mmu.sv hvl/huc_6280_gate7_tb.sv
	vvp /tmp/huc6280_gate7_tb.out

gate7: gate7_mmu gate7_integration

gate8:
	iverilog -g2012 -s huc_6280_gate8_tb -o /tmp/huc6280_gate8_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_gate8_tb.sv
	vvp /tmp/huc6280_gate8_tb.out

gate9_functional:
	iverilog -g2012 -s huc_6280_functional_tb -o /tmp/huc6280_functional_tb.out \
		hdl/huc_6280_regs.sv hdl/huc_6280_inst.sv hdl/huc_6280_core.sv \
		hvl/huc_6280_functional_tb.sv
	vvp /tmp/huc6280_functional_tb.out

gate9: gate3_regression gate9_functional

gates: gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate8 gate9

clean:
	-rm -f *.vvp

.PHONY: help gate1 gate2 gate3 gate4 gate5 gate6 gate7 gate7_mmu gate7_integration gate8 gate9 gate9_functional gate3_check gate3_smoke gate3_regression_compile gate3_regression gate3_klaus_compile gates clean