

#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
#------------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
MOS_6502_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

MOS_6502_TOPS := mos_6502
#------------------------------------------------------------------------------
# Localism
MOS_6502_HDL_DIRECTORY := $(abspath $(MOS_6502_DIRECTORY)/hdl)
MOS_6502_HVL_DIRECTORY := $(abspath $(MOS_6502_DIRECTORY)/hvl)
MOS_6502_INCLUDE       := $(abspath $(MOS_6502_DIRECTORY)/inc)
#------------------------------------------------------------------------------
# Include only the fixed-point blocks instantiated by the ALU.
FIXEDPOINT_DIRECTORY := $(IADTM_IP_DIRECTORY)/units/math/fixed_point
include $(FIXEDPOINT_DIRECTORY)/add/inc/add_filelist.mk
include $(FIXEDPOINT_DIRECTORY)/shift_rotate/inc/shift_rotate_filelist.mk
#------------------------------------------------------------------------------
# No DPI C-model for mos_6502
ALL_C_INCLUDE  =
ALL_C_FILES    =
ALL_VERILOG_HVL_FILES =
#------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(MOS_6502_INCLUDE)
#------------------------------------------------------------------------------
# Specify Verilog HDL Files (dependency order: leaf blocks first, top last)
ALL_VERILOG_HDL_FILES += \
	$(FIXEDPOINT_DIRECTORY)/hdl/fixed_point_add_subtract.sv \
	$(FIXEDPOINT_DIRECTORY)/hdl/fixed_point_shift_rotate.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_alu.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_register_file.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_program_counter.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_instruction_register.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_operand_latch.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_decoder.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_address_unit.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_branch_resolver.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_bus_interface.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_bus_controller.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_control_unit.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_interrupt_unit.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_status_register.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502_vector_sequencer.sv \
	$(MOS_6502_HDL_DIRECTORY)/mos_6502.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(MOS_6502_HVL_DIRECTORY)/mos_6502_tb.sv
