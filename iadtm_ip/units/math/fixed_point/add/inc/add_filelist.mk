#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY:= $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
ADD_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

ADD_MODELS := \
    Behavioral \
    DataFlow \
    Structural

ADD_TOPS := \
    add

#----------------------------------------------------------------------------------------
# Localism
ADD_HDL_DIRECTORY := $(abspath $(ADD_DIRECTORY)/hdl)
ADD_HVL_DIRECTORY := $(abspath $(ADD_DIRECTORY)/hvl)
ADD_INC_DIRECTORY := $(abspath $(ADD_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules

#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(ADD_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += $(ADD_HVL_DIRECTORY)/c_model/add.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(ADD_INC_DIRECTORY)
ALL_VERILOG_INCLUDE += $(ADD_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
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

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (compile order matters: interface → package → testbench)
ALL_VERILOG_HVL_FILES += \
    $(ADD_HVL_DIRECTORY)/interface/src/add_interface.sv \
    $(ADD_HVL_DIRECTORY)/add_hdl_pkg.sv \
    $(ADD_HVL_DIRECTORY)/add_tb.sv
