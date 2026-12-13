#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for coprocessor_1
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
COPROCESSOR_1_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
#----------------------------------------------------------------------------------------
# Localism
COPROCESSOR_1_HDL_DIRECTORY := $(abspath $(COPROCESSOR_1_DIRECTORY)/hdl)
COPROCESSOR_1_HVL_DIRECTORY := $(abspath $(COPROCESSOR_1_DIRECTORY)/hvl)
COPROCESSOR_1_INCLUDE := $(abspath $(COPROCESSOR_1_DIRECTORY)/inc)

COPROCESSOR_1_TOPS := coprocessor_1
#----------------------------------------------------------------------------------------
# Include submodules
include $(IADTM_IP_DIRECTORY)/units/math/floating_point/inc/floating_point_filelist.mk
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE +=
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_INCLUDE)
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/sequence_items/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/config/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/sequence/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/sequencer/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/monitor/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/driver/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/predictor/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/agent/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/score_board/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/environment/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_1_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
COPROCESSOR_1_MIPS32_1_HDL_PKG := $(abspath $(COPROCESSOR_1_DIRECTORY)/../hdl/mips32_1_hdl_pkg.sv)
ALL_VERILOG_HDL_FILES += \
    $(COPROCESSOR_1_MIPS32_1_HDL_PKG) \
    $(COPROCESSOR_1_HDL_DIRECTORY)/coprocessor_1_hdl_pkg.sv \
    $(COPROCESSOR_1_HDL_DIRECTORY)/fp_sqrt.sv \
    $(COPROCESSOR_1_HDL_DIRECTORY)/fp_convert.sv \
    $(COPROCESSOR_1_HDL_DIRECTORY)/fp_convert_d.sv \
    $(COPROCESSOR_1_HDL_DIRECTORY)/coprocessor_1.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
ALL_VERILOG_HVL_FILES += \
    $(COPROCESSOR_1_HVL_DIRECTORY)/interface/src/coprocessor_1_interface.sv \
    $(COPROCESSOR_1_HVL_DIRECTORY)/coprocessor_1_hvl_pkg.sv \
    $(COPROCESSOR_1_HVL_DIRECTORY)/coprocessor_1_tb.sv
