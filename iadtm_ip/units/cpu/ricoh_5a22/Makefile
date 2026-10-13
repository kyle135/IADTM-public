SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := cpu
UNIT_NAME := ricoh_5a22
FPGA_SYNTH_TOP := rico_5a22
# The regression bench is plusarg-driven (make regression), so it is not a TOPS entry.
TOPS := ricoh_5a22_register_file ricoh_5a22_decoder ricoh_5a22_alu

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(abspath $(THIS_MAKEFILE_DIRECTORY)/inc/ricoh_5a22_filelist.mk)

VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))

clean: clean_global

regression:
	python3 $(THIS_MAKEFILE_DIRECTORY)sw/run_regression.py

.PHONY: clean regression
