#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist fragment for apb_seven_segment HDL/HVL sources.
#------------------------------------------------------------------------------
#------------------------------------------------------------------------------
# Locate our top-level paths
#------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
APB_SEVEN_SEGMENT_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_SEVEN_SEGMENT_HDL_DIRECTORY := $(abspath $(APB_SEVEN_SEGMENT_DIRECTORY)/hdl)
APB_SEVEN_SEGMENT_HVL_DIRECTORY := $(abspath $(APB_SEVEN_SEGMENT_DIRECTORY)/hvl)
APB_SEVEN_SEGMENT_INCLUDE := $(abspath $(APB_SEVEN_SEGMENT_DIRECTORY)/inc)
APB_DIRECTORY := $(abspath $(APB_SEVEN_SEGMENT_DIRECTORY)/..)
SEVEN_SEGMENT_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/display/seven_segment/hdl)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_SEVEN_SEGMENT_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_DIRECTORY)/hdl/apb_hdl_pkg.sv \
	$(SEVEN_SEGMENT_HDL_DIRECTORY)/seven_segment.sv \
	$(APB_SEVEN_SEGMENT_HDL_DIRECTORY)/apb_seven_segment.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_SEVEN_SEGMENT_HVL_DIRECTORY)/apb_seven_segment_tb.sv
