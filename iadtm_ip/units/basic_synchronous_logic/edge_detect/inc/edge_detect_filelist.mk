
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     basic_synchronous_logic
# Unit Name:       edge_detect
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE          := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY        := $(dir $(CURRENT_MAKEFILE))
EDGE_DETECT_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
EDGE_DETECT_HDL_DIRECTORY := $(abspath $(EDGE_DETECT_DIRECTORY)/hdl)
EDGE_DETECT_HVL_DIRECTORY := $(abspath $(EDGE_DETECT_DIRECTORY)/hvl)
EDGE_DETECT_INCLUDE       := $(abspath $(EDGE_DETECT_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(EDGE_DETECT_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
# The unit ships behavioural + structural variants of positive- and negative-
# edge detectors. The legacy filelist referenced non-existent
# `(positive|negative)_edge_detect.sv` wrappers and a typo'd
# `structural_positive_edit_detect_dff.sv` — drop those, keep only the four
# real files.
ALL_VERILOG_HDL_FILES += \
	$(EDGE_DETECT_HDL_DIRECTORY)/behavioral_negative_edge_detect_dff.sv \
	$(EDGE_DETECT_HDL_DIRECTORY)/behavioral_positive_edge_detect_dff.sv \
	$(EDGE_DETECT_HDL_DIRECTORY)/structural_negative_edge_detect_dff.sv \
	$(EDGE_DETECT_HDL_DIRECTORY)/structural_positive_edge_detect_dff.sv

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(EDGE_DETECT_HVL_DIRECTORY)/edge_detect_tb.sv
