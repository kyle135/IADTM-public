#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist fragment for apb_io_decoder HDL/HVL sources.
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
APB_IO_DECODER_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_IO_DECODER_HDL_DIRECTORY := $(abspath $(APB_IO_DECODER_DIRECTORY)/hdl)
APB_IO_DECODER_HVL_DIRECTORY := $(abspath $(APB_IO_DECODER_DIRECTORY)/hvl)
APB_IO_DECODER_INCLUDE := $(abspath $(APB_IO_DECODER_DIRECTORY)/inc)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_IO_DECODER_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_IO_DECODER_HDL_DIRECTORY)/apb_io_decoder.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_IO_DECODER_HVL_DIRECTORY)/apb_io_decoder_tb.sv
