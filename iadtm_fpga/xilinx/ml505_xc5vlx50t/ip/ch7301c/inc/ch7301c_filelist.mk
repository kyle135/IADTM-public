# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
# Board-local unit - reach back into the real shared iadtm_ip/ root for
# ch7301c_dvi_tx's cross-unit deps (display/vga, peripheral/i2c) below.
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../../../iadtm_ip)
#----------------------------------------------------------------------------------------
# Localism
CH7301C_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
CH7301C_HDL_DIRECTORY := $(abspath $(CH7301C_DIRECTORY)/hdl)
CH7301C_HVL_DIRECTORY := $(abspath $(CH7301C_DIRECTORY)/hvl)
CH7301C_INCLUDE       := $(abspath $(CH7301C_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Cross-unit dependencies. ch7301c_dvi_tx instantiates vga_syn_counters from
# display/vga and i2c_master from peripheral/i2c; pull in both filelists so
# their HDL ships transparently.
include $(IADTM_IP_DIRECTORY)/units/display/vga/inc/vga_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/peripheral/i2c/inc/i2c_filelist.mk
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(CH7301C_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(CH7301C_HDL_DIRECTORY)/ch7301c_init.sv \
	$(CH7301C_HDL_DIRECTORY)/ch7301c_video_if.sv \
	$(CH7301C_HDL_DIRECTORY)/ch7301c_dvi_tx.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(CH7301C_HVL_DIRECTORY)/ch7301c_init_tb.sv \
	$(CH7301C_HVL_DIRECTORY)/ch7301c_video_if_tb.sv
