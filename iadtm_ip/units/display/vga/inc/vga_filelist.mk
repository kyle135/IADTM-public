# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
VGA_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
VGA_HDL_DIRECTORY := $(abspath $(VGA_DIRECTORY)/hdl)
VGA_HVL_DIRECTORY := $(abspath $(VGA_DIRECTORY)/hvl)
VGA_INCLUDE       := $(abspath $(VGA_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(VGA_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(VGA_HDL_DIRECTORY)/vga_syn_counters.sv \
	$(VGA_HDL_DIRECTORY)/vga_pixel_ram.sv \
	$(VGA_HDL_DIRECTORY)/vga_controller.sv \
	$(VGA_HDL_DIRECTORY)/vga_rgb888_to_rgb332.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(VGA_HVL_DIRECTORY)/vga_syn_counters_tb.sv
