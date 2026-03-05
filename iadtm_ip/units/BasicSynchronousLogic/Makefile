#------------------------------------------------------------------------------
# Licensing:  It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
# 			  under Creative Commons Attribution 4.0 International.
# Company:    It's All Digital To Me
# Engineer:   Kyle D. Gilsdorf
#
#
#----------------------------------------------------------------------------
#  ___                      _ _         _      
# |_ _|_ _  __ _ _ _ ___ __| (_)___ _ _| |_ ___
#  | || ' \/ _` | '_/ -_) _` | / -_) ' \  _(_-<
# |___|_||_\__, |_| \___\__,_|_\___|_||_\__/__/
#          |___/       
#------------------------------------------------------------------------------
#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL					:= /bin/bash
WHOAMI					:= $(shell whoami)
HOST_TYPE				:= $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY	    := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../..)
IP_NAME                 := BasicSynchronousLogic
UNIT_NAME               := BasicSynchronousLogic
TOP_NAME                := BasicSynchronousLogic
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/inc/$(IP_NAME)_filelist.mk

VERILOG_HDL_FILES       := $(BASICSYNCHRONOUSLOGIC_VERILOG_HDL_FILES)
VERILOG_HVL_FILES       := $(BASICSYNCHRONOUSLOGIC_VERILOG_HVL_FILES)

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
# Clean
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f *.o
	-rm -f transcript
	-rm -f modelsim.ini
	-rm -f *.wlf

# Simulate
questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

# Synthesize
synthesize_design: clean_global
.PHONY: clean questa_all xilinx_all synthesize_design