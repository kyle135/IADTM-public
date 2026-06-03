#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International 
#
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Module Name:     apb/Makefile
# Description:     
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
IP_NAME                 := apb
UNIT_NAME               := apb
TOP_NAME                := apb
ORFS_FRONTEND           := slang
ORFS_TOP                := apb_memory_interface
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/inc/$(IP_NAME)_filelist.mk

VERILOG_INCLUDE         := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES       := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(call uniq, $(ALL_VERILOG_HVL_FILES))
MODELS                  := $(APB_MODELS)
TOPS                    := $(APB_TOPS)
# WIDTH override removed: it maps to top_tb.N via VSIM_GENERICS/VCS_PARAMS,
# but apb_memory_interface_tb expects N=1024 (and the hvl_pkg's apb_vif_t
# typedef is hard-coded against $clog2(1024)=10).  Letting the TB's default
# N=1024 stand keeps the actual interface parameters consistent with the
# typedef so VCS's virtual-interface type check passes.
ALGORITHMS              := $(APB_ALGORITHMS)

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
	@# Clean submodules
	-$(MAKE) -C apb_memory_interface clean
	-$(MAKE) -C apb_ps2_controller clean

# Simulate
questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

# Synthesize
synthesize_design: clean_global
.PHONY: clean questa_all xilinx_all synthesize_design

