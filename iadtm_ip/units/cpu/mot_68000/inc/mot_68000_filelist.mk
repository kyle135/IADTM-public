# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# MOT_68000 local build/synthesis flow
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
MOT_68000_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

MOT_68000_TOPS := mot_68000

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
MOT_68000_HDL_DIRECTORY := $(abspath $(MOT_68000_DIRECTORY)/hdl)
MOT_68000_HVL_DIRECTORY := $(abspath $(MOT_68000_DIRECTORY)/hvl)
MOT_68000_INCLUDE       := $(abspath $(MOT_68000_DIRECTORY)/inc)

#------------------------------------------------------------------------------
# No DPI C-model for mot_68000
#------------------------------------------------------------------------------
ALL_C_INCLUDE  :=
ALL_C_FILES    :=

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += $(MOT_68000_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files (dependency order: leaf blocks first, top last)
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_register_file.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_program_counter.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_status_register.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_instruction_register.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_decoder.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_ea_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_movem_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_move_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_alu.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_shift_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_bit_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_condition_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_branch_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_bus_cycle_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_bus_grant.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_bus_arbiter.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_stack_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_operand_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_muldiv.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_cycle_table.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_bcd.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_fetch_sequencer.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_prefetch.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_prefetch_queue.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_bus_schedule.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_control_length_unit.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_fetch_controller.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_instruction_prefix.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000.sv \
	$(MOT_68000_HDL_DIRECTORY)/mot_68000_system.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(MOT_68000_HVL_DIRECTORY)/mot_68000_tb.sv \
	$(MOT_68000_HVL_DIRECTORY)/mot_68000_ea_tb.sv
