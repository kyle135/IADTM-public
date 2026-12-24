#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
ALU_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
ALU_IADTM_IP_DIRECTORY := $(IADTM_IP_DIRECTORY)
#------------------------------------------------------------------------------
ALU_TOPS := alu
#----------------------------------------------------------------------------------------
# Localism
ALU_HDL_DIRECTORY := $(abspath $(ALU_DIRECTORY)/hdl)
ALU_HVL_DIRECTORY := $(abspath $(ALU_DIRECTORY)/hvl)
ALU_INCLUDE := $(abspath $(ALU_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
include $(IADTM_IP_DIRECTORY)/units/basic_combinational_logic/inc/basic_combinational_logic_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/math/fixed_point/inc/fixed_point_filelist.mk
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(ALU_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += $(ALU_HVL_DIRECTORY)/c_model/aluc_model.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(ALU_IADTM_IP_DIRECTORY)/units/cpu/mips32_1/hdl \
	$(ALU_INCLUDE) \
	$(ALU_HVL_DIRECTORY)/sequence_items/src \
	$(ALU_HVL_DIRECTORY)/config/src \
	$(ALU_HVL_DIRECTORY)/sequence/src \
	$(ALU_HVL_DIRECTORY)/sequencer/src \
	$(ALU_HVL_DIRECTORY)/monitor/src \
	$(ALU_HVL_DIRECTORY)/driver/src \
	$(ALU_HVL_DIRECTORY)/predictor/src \
	$(ALU_HVL_DIRECTORY)/agent/src \
	$(ALU_HVL_DIRECTORY)/score_board/src \
	$(ALU_HVL_DIRECTORY)/environment/src \
	$(ALU_HVL_DIRECTORY)/test/src \
	$(ALU_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
	$(ALU_IADTM_IP_DIRECTORY)/units/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv \
	$(ALU_HDL_DIRECTORY)/alu_hdl_pkg.sv \
	$(ALU_HDL_DIRECTORY)/alu_add_subtract.sv \
	$(ALU_HDL_DIRECTORY)/alu_compare.sv \
	$(ALU_HDL_DIRECTORY)/alu_count.sv \
	$(ALU_HDL_DIRECTORY)/alu_shift.sv \
	$(ALU_HDL_DIRECTORY)/alu_multiply_divide.sv \
	$(ALU_HDL_DIRECTORY)/alu_divide.sv \
	$(ALU_HDL_DIRECTORY)/alu_multiply.sv \
	$(ALU_HDL_DIRECTORY)/alu_fast_add.sv \
	$(ALU_HDL_DIRECTORY)/alu_logical.sv \
	$(ALU_HDL_DIRECTORY)/alu.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(ALU_HVL_DIRECTORY)/interface/src/alu_interface.sv \
	$(ALU_HVL_DIRECTORY)/alu_hvl_pkg.sv \
	$(ALU_HVL_DIRECTORY)/alu_tb.sv
