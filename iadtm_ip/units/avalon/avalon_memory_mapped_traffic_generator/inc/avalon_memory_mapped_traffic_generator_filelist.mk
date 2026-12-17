# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AMMTG_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
AMMTG_HDL_DIRECTORY := $(abspath $(AMMTG_DIRECTORY)/hdl)
AMMTG_HVL_DIRECTORY := $(abspath $(AMMTG_DIRECTORY)/hvl)
AMMTG_INCLUDE       := $(abspath $(AMMTG_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(AMMTG_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(AMMTG_HDL_DIRECTORY)/performance_counter.sv \
	$(AMMTG_HDL_DIRECTORY)/avalon_memory_mapped_traffic_generator.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(AMMTG_HVL_DIRECTORY)/avalon_memory_mapped_traffic_generator_tb.sv
