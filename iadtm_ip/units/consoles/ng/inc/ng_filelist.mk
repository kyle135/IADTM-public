#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the Neo Geo console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
NG_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench (base name, tools.mk appends _tb).
NG_TOPS := \
	ng \
	ng_clkgen \
	ng_cpu_map \
	ng_gate2 \
	ng_io \
	ng_irq \
	ng_watchdog
#------------------------------------------------------------------------------
# Localism
NG_HDL_DIRECTORY := $(abspath $(NG_DIRECTORY)/hdl)
NG_HVL_DIRECTORY := $(abspath $(NG_DIRECTORY)/hvl)
#------------------------------------------------------------------------------
# Cross-unit dependencies
MOT_68000_DIRECTORY := $(IADTM_IP_DIRECTORY)/units/cpu/mot_68000
MEMORY_DIRECTORY    := $(IADTM_IP_DIRECTORY)/units/memory
#------------------------------------------------------------------------------
# No DPI C-model for the Neo Geo
ALL_C_INCLUDE =
ALL_C_FILES   =
#------------------------------------------------------------------------------
# Specify Verilog Include Directories (hvl holds the benches' ng_map_ref.svh)
ALL_VERILOG_INCLUDE += $(NG_HDL_DIRECTORY) $(NG_HVL_DIRECTORY)
#------------------------------------------------------------------------------
# Specify Verilog HDL Files (dependency order: leaf blocks first, top last)
ALL_VERILOG_HDL_FILES += \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_register_file.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_program_counter.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_status_register.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_instruction_register.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_decoder.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_ea_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_movem_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_move_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_alu.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_shift_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bit_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_condition_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_branch_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bus_cycle_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bus_grant.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bus_arbiter.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_stack_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_operand_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_muldiv.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_cycle_table.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bcd.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_fetch_sequencer.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_prefetch.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_prefetch_queue.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_control_length_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_fetch_controller.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_instruction_prefix.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000.sv \
	$(MEMORY_DIRECTORY)/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
	$(NG_HDL_DIRECTORY)/ng_clkgen.sv \
	$(NG_HDL_DIRECTORY)/ng_cpu_map.sv \
	$(NG_HDL_DIRECTORY)/ng_io.sv \
	$(NG_HDL_DIRECTORY)/ng_irq.sv \
	$(NG_HDL_DIRECTORY)/ng_watchdog.sv \
	$(NG_HDL_DIRECTORY)/ng.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(NG_HVL_DIRECTORY)/ng_rom_model.sv \
	$(NG_HVL_DIRECTORY)/ng_clkgen_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_cpu_map_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_io_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_irq_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_watchdog_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_gate2_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_tb.sv
