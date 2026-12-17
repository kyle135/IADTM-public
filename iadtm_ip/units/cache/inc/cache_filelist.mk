# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)
#----------------------------------------------------------------------------------------
# Localism
CACHE_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
CACHE_INCLUDE       := $(abspath $(CACHE_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(CACHE_INCLUDE)
#----------------------------------------------------------------------------------------
#
include $(abspath $(CACHE_DIRECTORY)/direct_mapped_cache_controller/inc/direct_mapped_cache_controller_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
ALL_VERILOG_HDL_FILES +=
ALL_VERILOG_HVL_FILES +=
