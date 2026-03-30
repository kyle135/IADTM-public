#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
SIMPLEDUALPORTMEMORY_HDL_DIRECTORY         := $(abspath $(IADTM_IP_DIRECTORY)/units/Memory/simple_dual_port_memory/hdl)
SIMPLEDUALPORTMEMORY_HDL_INCLUDE           := $(abspath $(IADTM_IP_DIRECTORY)/units/Memory/simple_dual_port_memory/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(SIMPLEDUALPORTMEMORY_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(SIMPLEDUALPORTMEMORY_HDL_DIRECTORY)/simple_dual_port_memory.sv
