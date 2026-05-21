#----------------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist for the periph_top peripheral subsystem (GPIO/UART/Timer
#               behind an AHB slave port).
#----------------------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE        := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY      := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
PERIPH_TOP_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
AHB_DIRECTORY            := $(abspath $(PERIPH_TOP_DIRECTORY)/..)
PERIPH_TOP_HDL_DIRECTORY := $(abspath $(PERIPH_TOP_DIRECTORY)/hdl)
PERIPH_TOP_HVL_DIRECTORY := $(abspath $(PERIPH_TOP_DIRECTORY)/hvl)
PERIPH_TOP_INCLUDE       := $(abspath $(PERIPH_TOP_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# No sub-module dependencies — periph_top is self-contained (GPIO/UART/Timer
# all inlined; AHB pipeline implemented locally without referencing ahb_hdl_pkg).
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
    $(PERIPH_TOP_INCLUDE) \
    $(PERIPH_TOP_HVL_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES   += \
    $(PERIPH_TOP_HDL_DIRECTORY)/periph_top.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES   += \
    $(PERIPH_TOP_HVL_DIRECTORY)/periph_top_tb.sv
