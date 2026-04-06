#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE                := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY              := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY              := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
TRUEDUALPORTMEMORY_HDL_DIRECTORY:= $(abspath $(IADTM_IP_DIRECTORY)/units/memory/true_dual_port_memory/hdl)
TRUEDUALPORTMEMORY_HDL_INCLUDE  := $(abspath $(IADTM_IP_DIRECTORY)/units/memory/true_dual_port_memory/inc)
#-------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(TRUEDUALPORTMEMORY_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(TRUEDUALPORTMEMORY_HDL_DIRECTORY)/TrueDualPortMemory.sv
