# Author: Kyle D. Gilsdorf
#-------------------------------------------------------------------------------
SHIFT_REGISTER_INC_MAKEFILE  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
SHIFT_REGISTER_INC_DIR       := $(dir $(SHIFT_REGISTER_INC_MAKEFILE))
SHIFT_REGISTER_HDL_DIRECTORY := $(abspath $(SHIFT_REGISTER_INC_DIR)/../hdl)
SHIFT_REGISTER_HVL_DIRECTORY := $(abspath $(SHIFT_REGISTER_INC_DIR)/../hvl)

export ALL_VERILOG_INCLUDE   +=

export ALL_VERILOG_HDL_FILES += \
	$(SHIFT_REGISTER_HDL_DIRECTORY)/shift_register.sv

export ALL_VERILOG_HVL_FILES += \
	$(SHIFT_REGISTER_HVL_DIRECTORY)/left_shift_register_tb.sv
