# Author: Kyle D. Gilsdorf
MAKEFILE_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
ADD_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
ADD_HDL_DIRECTORY := $(abspath $(ADD_DIRECTORY)/hdl)

ALL_VERILOG_HDL_FILES += \
    $(ADD_HDL_DIRECTORY)/block_carry_look_ahead_add.sv \
    $(ADD_HDL_DIRECTORY)/brent_kung_add.sv \
    $(ADD_HDL_DIRECTORY)/carry_look_ahead_add.sv \
    $(ADD_HDL_DIRECTORY)/carry_look_ahead_generator.sv \
    $(ADD_HDL_DIRECTORY)/carry_save_add.sv \
    $(ADD_HDL_DIRECTORY)/carry_select_add.sv \
    $(ADD_HDL_DIRECTORY)/carry_skip_add.sv \
    $(ADD_HDL_DIRECTORY)/full_add.sv \
    $(ADD_HDL_DIRECTORY)/half_add.sv \
    $(ADD_HDL_DIRECTORY)/kogge_stone_add.sv \
    $(ADD_HDL_DIRECTORY)/reduced_full_add.sv \
    $(ADD_HDL_DIRECTORY)/ripple_carry_add.sv \
    $(ADD_HDL_DIRECTORY)/add.sv