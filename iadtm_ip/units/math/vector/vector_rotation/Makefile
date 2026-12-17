# Author: Kyle D. Gilsdorf
SHELL := /bin/bash
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME := math
UNIT_NAME := vector_rotation
TOP_NAME := vector_rotation
LIBRELANE_TOP := $(TOP_NAME)
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/math/fixed_point/add/inc/add_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/math/fixed_point/shift_rotate/inc/shift_rotate_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/math/fixed_point/cordic/inc/cordic_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/math/vector/vector_rotation/inc/vector_rotation_filelist.mk)
TOPS := $(TOP_NAME)
VERILOG_INCLUDE := $(sort $(ALL_VERILOG_INCLUDE))
# Packages first: math_common_pkg sorts after the sources that import it.
VERILOG_HDL_FILES := $(filter %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES))) \
                     $(filter-out %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES)))
VERILOG_HVL_FILES := $(VECTOR_ROTATION_HVL_DIRECTORY)/vector_rotation_tb.sv
clean:
	-rm -rf obj_dir_*
	-rm -f *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir work
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all
