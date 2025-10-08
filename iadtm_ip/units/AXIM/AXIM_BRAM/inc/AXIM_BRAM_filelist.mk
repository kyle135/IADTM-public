#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_BRAM_HDL_DIRECTORY     := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_BRAM/hdl)
AXIM_BRAM_HDL_INCLUDE       := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_BRAM/inc)
#----------------------------------------------------------------------------------------
# Dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/units/Memory/SimpleDualPortMemory/inc/SimpleDualPortMemory_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(AXIM_BRAM_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(AXIM_BRAM_HDL_DIRECTORY)/AXIM_BRAM.sv
