#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist for coprocessor_0 module.
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
COPROCESSOR_0_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

COPROCESSOR_0_TOPS := coprocessor_0
#----------------------------------------------------------------------------------------
# Localism
COPROCESSOR_0_HDL_DIRECTORY := $(abspath $(COPROCESSOR_0_DIRECTORY)/hdl)
COPROCESSOR_0_HVL_DIRECTORY := $(abspath $(COPROCESSOR_0_DIRECTORY)/hvl)
COPROCESSOR_0_INCLUDE := $(abspath $(COPROCESSOR_0_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE +=
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_INCLUDE)
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/sequence_items/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/config/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/sequence/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/sequencer/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/monitor/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/driver/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/predictor/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/agent/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/score_board/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/environment/src
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
COPROCESSOR_0_MIPS32_1_HDL_PKG := $(abspath $(COPROCESSOR_0_DIRECTORY)/../hdl/mips32_1_hdl_pkg.sv)
ALL_VERILOG_HDL_FILES += \
	$(COPROCESSOR_0_MIPS32_1_HDL_PKG) \
	$(COPROCESSOR_0_HDL_DIRECTORY)/coprocessor_0_hdl_pkg.sv \
	$(COPROCESSOR_0_HDL_DIRECTORY)/coprocessor_0.sv \
	$(COPROCESSOR_0_HDL_DIRECTORY)/coprocessor_0_r3000a.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(COPROCESSOR_0_HVL_DIRECTORY)/interface/src/coprocessor_0_interface.sv \
	$(COPROCESSOR_0_HVL_DIRECTORY)/coprocessor_0_hvl_pkg.sv \
	$(COPROCESSOR_0_HVL_DIRECTORY)/coprocessor_0_tb.sv
