


#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
MIPS32_1_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

MIPS32_1_TOPS := mips32_1
#----------------------------------------------------------------------------------------
# Localism
MIPS32_1_HDL_DIRECTORY := $(abspath $(MIPS32_1_DIRECTORY)/hdl)
MIPS32_1_HVL_DIRECTORY := $(abspath $(MIPS32_1_DIRECTORY)/hvl)
MIPS32_1_INCLUDE := $(abspath $(MIPS32_1_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
include $(IADTM_IP_DIRECTORY)/units/apb/apb_memory_interface/inc/apb_memory_interface_filelist.mk
include $(MIPS32_1_DIRECTORY)/alu/inc/alu_filelist.mk
include $(MIPS32_1_DIRECTORY)/program_counter/inc/program_counter_filelist.mk
include $(MIPS32_1_DIRECTORY)/registers/inc/registers_filelist.mk
include $(MIPS32_1_DIRECTORY)/instruction_decoder/inc/instruction_decoder_filelist.mk
include $(MIPS32_1_DIRECTORY)/data_memory/inc/data_memory_filelist.mk
include $(MIPS32_1_DIRECTORY)/instruction_memory/inc/instruction_memory_filelist.mk
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
# FIX ME LATER: add C-Model. Append with +=: assigning here would drop the submodules'
# models, aluc_model.c among them.
# ALL_C_FILES += $(MIPS32_1_HVL_DIRECTORY)/c_model/mips32_1_c_model.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(MIPS32_1_INCLUDE)
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/sequence/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/sequence_items/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/sequencer/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/config/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/driver/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/monitor/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/predictor/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/score_board/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/agent/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/environment/src
ALL_VERILOG_INCLUDE += $(MIPS32_1_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Include MMU submodule filelist
include $(MIPS32_1_DIRECTORY)/memory_management_unit/inc/memory_management_unit_filelist.mk
#----------------------------------------------------------------------------------------
# Include coprocessor_0 and coprocessor_1 filelists
# These contribute their own HDL + HVL files so no duplicate entries are needed below.
include $(MIPS32_1_DIRECTORY)/coprocessor_0/inc/coprocessor_0_filelist.mk
include $(MIPS32_1_DIRECTORY)/coprocessor_1/inc/coprocessor_1_filelist.mk
#----------------------------------------------------------------------------------------
# Include floating_point IP (used by coprocessor_1 for IEEE 754 SP arithmetic)
include $(IADTM_IP_DIRECTORY)/units/math/floating_point/inc/floating_point_arithmetic_filelist.mk
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
	$(MIPS32_1_HDL_DIRECTORY)/mips32_1_hdl_pkg.sv \
	$(MIPS32_1_HDL_DIRECTORY)/mips32_1_ejtag.sv \
	$(MIPS32_1_HDL_DIRECTORY)/mips32_1.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(MIPS32_1_HVL_DIRECTORY)/interface/src/mips32_1_interface.sv \
	$(MIPS32_1_HVL_DIRECTORY)/mips32_1_hvl_pkg.sv \
	$(MIPS32_1_HVL_DIRECTORY)/mips32_1_tb.sv
