
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     Basic Synchronous Logic
#
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export BASICSYNCHRONOUSLOGIC_INC_CURRENT_MAKEFILE	:= $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export BASICSYNCHRONOUSLOGIC_INC_MAKEFILE_DIRECTORY := $(dir $(BASICSYNCHRONOUSLOGIC_INC_CURRENT_MAKEFILE))
export BASICSYNCHRONOUSLOGIC_HDL_DIRECTORY          := $(abspath $(BASICSYNCHRONOUSLOGIC_INC_MAKEFILE_DIRECTORY)/../hdl)
export BASICSYNCHRONOUSLOGIC_HVL_DIRECTORY          := $(abspath $(BASICSYNCHRONOUSLOGIC_INC_MAKEFILE_DIRECTORY)/../hvl)
export BASICSYNCHRONOUSLOGIC_DIRECTORY              := $(abspath $(BASICSYNCHRONOUSLOGIC_INC_MAKEFILE_DIRECTORY)/..)

include $(BASICSYNCHRONOUSLOGIC_DIRECTORY)/DFF/inc/DFF_filelist.mk
include $(BASICSYNCHRONOUSLOGIC_DIRECTORY)/Counters/inc/Counters_filelist.mk
include $(BASICSYNCHRONOUSLOGIC_DIRECTORY)/EdgeDetect/inc/EdgeDetect_filelist.mk
include $(BASICSYNCHRONOUSLOGIC_DIRECTORY)/ToggleDFF/inc/ToggleDFF_filelist.mk

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
export BASICSYNCHRONOUSLOGIC_VERILOG_HDL_FILES     := \
	$(DFF_VERILOG_HDL_FILES) \
	$(COUNTERS_VERILOG_HDL_FILES) \
	$(EDGEDETECT_VERILOG_HDL_FILES) \
	$(TOGGLEDFF_VERILOG_HDL_FILES)

export BASICSYNCHRONOUSLOGIC_VERILOG_HVL_FILES     := \
	$(DFF_VERILOG_HVL_FILES) \
	$(COUNTERS_VERILOG_HVL_FILES) \
	$(EDGEDETECT_VERILOG_HVL_FILES) \
	$(TOGGLEDFF_VERILOG_HVL_FILES)

ALL_VERILOG_HDL_FILES += $(BASICSYNCHRONOUSLOGIC_VERILOG_HDL_FILES)
ALL_VERILOG_HVL_FILES += $(BASICSYNCHRONOUSLOGIC_VERILOG_HVL_FILES)
