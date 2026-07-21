SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME := basic_combinational_logic
UNIT_NAME := vector_rotation
TOP_NAME := vector_rotation
ORFS_TOP := $(TOP_NAME)
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/basic_combinational_logic/vector_rotation/inc/vector_rotation_filelist.mk)
TOPS := $(TOP_NAME)
VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
clean:
	-rm -f *.vcd *.vvp *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir work
iverilog_all: .iverilog.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp
.PHONY: clean iverilog_all xilinx_all questa_all
