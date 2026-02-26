#----------------------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
APBMEMORYINTERFACE_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_DIRECTORY := $(abspath $(APBMEMORYINTERFACE_DIRECTORY)/..)
APBMEMORYINTERFACE_HDL_DIRECTORY := $(abspath $(APBMEMORYINTERFACE_DIRECTORY)/hdl)
APBMEMORYINTERFACE_HVL_DIRECTORY := $(abspath $(APBMEMORYINTERFACE_DIRECTORY)/hvl)
APBMEMORYINTERFACE_INCLUDE := $(abspath $(APBMEMORYINTERFACE_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
include $(IADTM_IP_DIRECTORY)/units/Memory/SimpleMemory/inc/SimpleMemory_filelist.mk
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
	$(APB_DIRECTORY)/hdl/APB_hdl_pkg.sv \
	$(APBMEMORYINTERFACE_HDL_DIRECTORY)/APBMemoryInterface.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(APB_DIRECTORY)/hvl/APB_hvl_pkg.sv \
	$(APB_DIRECTORY)/hvl/Interface/src/APBInterface.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Interface/src/APBMemoryInterface_Interface.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/APBMemoryInterface_hvl_pkg.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/APBMemoryInterface_tb.sv
