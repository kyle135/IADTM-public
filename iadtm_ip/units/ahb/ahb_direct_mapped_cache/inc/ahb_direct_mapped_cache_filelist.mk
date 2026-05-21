#----------------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist for ahb_direct_mapped_cache: an AHB-Lite slave
#               wrapper around the protocol-agnostic direct_mapped_cache_controller
#               (which lives under cache/). Importing this filelist pulls in
#               the controller's package + RTL automatically.
#----------------------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE        := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY      := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AHB_DMC_DIRECTORY        := $(abspath $(MAKEFILE_DIRECTORY)/..)
AHB_DIRECTORY            := $(abspath $(AHB_DMC_DIRECTORY)/..)
AHB_DMC_HDL_DIRECTORY    := $(abspath $(AHB_DMC_DIRECTORY)/hdl)
AHB_DMC_INCLUDE          := $(abspath $(AHB_DMC_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Pull in the protocol-agnostic cache controller (which it instantiates).
include $(IADTM_IP_DIRECTORY)/units/cache/direct_mapped_cache_controller/inc/direct_mapped_cache_controller_filelist.mk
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
    $(AHB_DMC_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES   += \
    $(AHB_DMC_HDL_DIRECTORY)/ahb_direct_mapped_cache.sv
