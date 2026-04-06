#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist for program_counter module.
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
PROGRAM_COUNTER_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

PROGRAM_COUNTER_TOPS := program_counter
#----------------------------------------------------------------------------------------
# Localism
PROGRAM_COUNTER_HDL_DIRECTORY := $(abspath $(PROGRAM_COUNTER_DIRECTORY)/hdl)
PROGRAM_COUNTER_HVL_DIRECTORY := $(abspath $(PROGRAM_COUNTER_DIRECTORY)/hvl)
PROGRAM_COUNTER_INCLUDE := $(abspath $(PROGRAM_COUNTER_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_INCLUDE)
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/sequence_items/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/config/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/sequence/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/sequencer/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/monitor/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/driver/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/predictor/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/agent/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/score_board/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/environment/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(PROGRAM_COUNTER_DIRECTORY)/../hdl/mips32_1_hdl_pkg.sv \
	$(PROGRAM_COUNTER_HDL_DIRECTORY)/program_counter.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(PROGRAM_COUNTER_HVL_DIRECTORY)/interface/src/program_counter_interface.sv \
	$(PROGRAM_COUNTER_HVL_DIRECTORY)/program_counter_hvl_pkg.sv \
	$(PROGRAM_COUNTER_HVL_DIRECTORY)/program_counter_tb.sv
