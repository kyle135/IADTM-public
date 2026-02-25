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
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)
ADD_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

ADD_MODELS := \
    Behavioral \
    DataFlow \
    Structural

ADD_TOPS := \
    Add

#----------------------------------------------------------------------------------------
# Localism
ADD_HDL_DIRECTORY := $(abspath $(ADD_DIRECTORY)/hdl)
ADD_HVL_DIRECTORY := $(abspath $(ADD_DIRECTORY)/hvl)
ADD_INC_DIRECTORY := $(abspath $(ADD_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules

#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(ADD_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += $(ADD_HVL_DIRECTORY)/CModel/Add.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(ADD_INC_DIRECTORY)
ALL_VERILOG_INCLUDE += $(ADD_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
    $(ADD_HDL_DIRECTORY)/BlockCarryLookAheadAdd.sv \
    $(ADD_HDL_DIRECTORY)/CarryLookAheadAdd.sv \
    $(ADD_HDL_DIRECTORY)/CarryLookAheadGenerator.sv \
    $(ADD_HDL_DIRECTORY)/CarrySaveAdd.sv \
    $(ADD_HDL_DIRECTORY)/CarrySelectAdd.sv \
    $(ADD_HDL_DIRECTORY)/CarrySkipAdd.sv \
    $(ADD_HDL_DIRECTORY)/FullAdd.sv \
    $(ADD_HDL_DIRECTORY)/HalfAdd.sv \
    $(ADD_HDL_DIRECTORY)/ReducedFullAdd.sv \
    $(ADD_HDL_DIRECTORY)/RippleCarryAdd.sv \
    $(ADD_HDL_DIRECTORY)/Add.sv

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (compile order matters: interface → package → testbench)
ALL_VERILOG_HVL_FILES += \
    $(ADD_HVL_DIRECTORY)/Interface/src/AddInterface.sv \
    $(ADD_HVL_DIRECTORY)/AddHDL_pkg.sv \
    $(ADD_HVL_DIRECTORY)/Add_tb.sv
