#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
DATAMEMORY_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

DATAMEMORY_TOPS := data_memory
#----------------------------------------------------------------------------------------
# Localism
DATAMEMORY_HDL_DIRECTORY := $(abspath $(DATAMEMORY_DIRECTORY)/hdl)
DATAMEMORY_HVL_DIRECTORY := $(abspath $(DATAMEMORY_DIRECTORY)/hvl)
DATAMEMORY_INCLUDE := $(abspath $(DATAMEMORY_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE +=
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(DATAMEMORY_INCLUDE)
ALL_VERILOG_INCLUDE += \
	$(DATAMEMORY_HVL_DIRECTORY)/config/src \
	$(DATAMEMORY_HVL_DIRECTORY)/sequence_items/src \
	$(DATAMEMORY_HVL_DIRECTORY)/sequence/src \
	$(DATAMEMORY_HVL_DIRECTORY)/monitor/src \
	$(DATAMEMORY_HVL_DIRECTORY)/driver/src \
	$(DATAMEMORY_HVL_DIRECTORY)/agent/src \
	$(DATAMEMORY_HVL_DIRECTORY)/score_board/src \
	$(DATAMEMORY_HVL_DIRECTORY)/environment/src \
	$(DATAMEMORY_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(IADTM_IP_DIRECTORY)/units/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv \
	$(DATAMEMORY_HDL_DIRECTORY)/data_memory.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(DATAMEMORY_HVL_DIRECTORY)/interface/src/data_memory_interface.sv \
	$(DATAMEMORY_HVL_DIRECTORY)/data_memory_hdl_pkg.sv \
	$(DATAMEMORY_HVL_DIRECTORY)/data_memory_tb.sv
