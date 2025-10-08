#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
SIMPLEMEMORY_HDL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/Memory/SimpleMemory/hdl)
SIMPLEMEMORY_HDL_INCLUDE     := $(abspath $(IADTM_IP_DIRECTORY)/units/Memory/SimpleMemory/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(SIMPLEMEMORY_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(SIMPLEMEMORY_HDL_DIRECTORY)/SimpleMemory.sv
