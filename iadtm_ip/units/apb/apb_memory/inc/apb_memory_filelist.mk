# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
APBMEMORY_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_DIRECTORY := $(abspath $(APBMEMORY_DIRECTORY)/..)
APBMEMORY_HDL_DIRECTORY := $(abspath $(APBMEMORY_DIRECTORY)/hdl)
APBMEMORY_HVL_DIRECTORY := $(abspath $(APBMEMORY_DIRECTORY)/hvl)
APBMEMORY_INCLUDE := $(abspath $(APBMEMORY_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
include $(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/inc/simple_dual_port_memory_filelist.mk
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += 
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(APB_DIRECTORY)/.. \
	$(APBMEMORY_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(APB_DIRECTORY)/hdl/apb_hdl_pkg.sv \
	$(APBMEMORY_HDL_DIRECTORY)/apb_memory.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(APB_DIRECTORY)/hvl/apb_hvl_pkg.sv \
	$(APB_DIRECTORY)/hvl/interface/src/apb_interface.sv \
	$(APBMEMORY_HVL_DIRECTORY)/apb_memory_tb.sv
