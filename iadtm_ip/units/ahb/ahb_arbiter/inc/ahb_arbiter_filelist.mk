#----------------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist for the ahb_arbiter unit and its UVM testbench.
#               Included by the unit Makefile and by any parent unit that
#               instantiates ahb_arbiter (e.g. mips32_1x4).
#----------------------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE        := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY      := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AHB_ARB_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)
AHB_DIRECTORY           := $(abspath $(AHB_ARB_DIRECTORY)/..)
AHB_ARB_HDL_DIRECTORY   := $(abspath $(AHB_ARB_DIRECTORY)/hdl)
AHB_ARB_HVL_DIRECTORY   := $(abspath $(AHB_ARB_DIRECTORY)/hvl)
AHB_ARB_INCLUDE         := $(abspath $(AHB_ARB_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# No sub-module dependencies — ahb_arbiter is self-contained.
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE           +=
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES             +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE     += \
    $(AHB_DIRECTORY)/.. \
    $(AHB_ARB_HVL_DIRECTORY) \
    $(AHB_ARB_HVL_DIRECTORY)/interface/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES   += \
    $(AHB_DIRECTORY)/hdl/ahb_hdl_pkg.sv \
    $(AHB_ARB_HDL_DIRECTORY)/ahb_arbiter.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES   += \
    $(AHB_DIRECTORY)/hvl/ahb_hvl_pkg.sv \
    $(AHB_ARB_HVL_DIRECTORY)/interface/src/ahb_arbiter_interface.sv \
    $(AHB_ARB_HVL_DIRECTORY)/ahb_arbiter_hvl_pkg.sv \
    $(AHB_ARB_HVL_DIRECTORY)/ahb_arbiter_tb.sv
