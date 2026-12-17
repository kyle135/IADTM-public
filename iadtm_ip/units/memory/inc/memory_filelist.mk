# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)
#----------------------------------------------------------------------------------------
# Localism
MEMORY_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
MEMORY_HDL_DIRECTORY := $(abspath $(MEMORY_DIRECTORY)/hdl)
MEMORY_HVL_DIRECTORY := $(abspath $(MEMORY_DIRECTORY)/hvl)
MEMORY_INCLUDE := $(abspath $(MEMORY_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(MEMORY_INCLUDE)
#----------------------------------------------------------------------------------------
# 
include $(abspath $(MEMORY_DIRECTORY)/simple_dual_port_memory/inc/simple_dual_port_memory_filelist.mk)
include $(abspath $(MEMORY_DIRECTORY)/simple_dual_port_memory/inc/simple_dual_port_memory_filelist.mk)
include $(abspath $(MEMORY_DIRECTORY)/true_dual_port_memory/inc/true_dual_port_memory_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
ALL_VERILOG_HDL_FILES += 
ALL_VERILOG_HVL_FILES +=
