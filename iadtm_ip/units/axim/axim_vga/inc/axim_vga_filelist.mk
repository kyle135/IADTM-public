# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY            := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_VGA_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_vga/hdl)
AXIM_VGA_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_vga/inc)
AXIM_VGA_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_vga/hvl)

include $(abspath $(IADTM_IP_DIRECTORY)/units/display/vga/inc/vga_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE    += $(AXIM_VGA_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES  += \
        $(AXIM_VGA_HDL_DIRECTORY)/axim_vga.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES  += \
        $(AXIM_VGA_HVL_DIRECTORY)/axim_vga_tb.sv
