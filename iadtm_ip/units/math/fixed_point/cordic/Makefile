# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IP_NAME                 := math
UNIT_NAME               := fixed_point
SUB_NAME                := cordic
TOP_NAME                := cordic
LIBRELANE_TOP           := $(TOP_NAME)

# Delay cells stay available to design repair: slow-corner setup slack -0.31 against -0.51 ns without
LIBRELANE_CONFIG_OVERRIDES := 'EXTRA_EXCLUDED_CELLS=[]'
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/add/inc/add_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/shift_rotate/inc/shift_rotate_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/$(SUB_NAME)/inc/$(SUB_NAME)_filelist.mk)

TOPS              := cordic cordic_function cordic_rotation
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
# Packages first: math_common_pkg sorts after the sources that import it.
VERILOG_HDL_FILES := $(filter %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES))) \
                     $(filter-out %_pkg.sv,$(sort $(ALL_VERILOG_HDL_FILES)))
VERILOG_HVL_FILES := $(CORDIC_HVL_DIRECTORY)/cordic_tb.sv \
                     $(CORDIC_HVL_DIRECTORY)/cordic_function_tb.sv \
                     $(CORDIC_HVL_DIRECTORY)/cordic_rotation_tb.sv

clean:
	-rm -rf obj_dir_*
	-rm -f cordic_tb cordic_function_tb cordic_rotation_tb *.vcd *.vcd.fst *.jou *.log *.pb *.wdb *.timestamp
	-rm -rf xsim.dir work

verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

.PHONY: clean verilator_all xilinx_all questa_all