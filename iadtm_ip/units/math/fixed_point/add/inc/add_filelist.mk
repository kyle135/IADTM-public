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

include $(ADD_INC_DIRECTORY)/add_hdl_filelist.mk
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
# Specify Verilog HVL Files (compile order matters: interface → package → testbench)
ALL_VERILOG_HVL_FILES += \
    $(ADD_HVL_DIRECTORY)/interface/src/add_interface.sv \
    $(ADD_HVL_DIRECTORY)/add_hdl_pkg.sv \
    $(ADD_HVL_DIRECTORY)/add_tb.sv
