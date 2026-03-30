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
ALL_C_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_INCLUDE)
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/SequenceItems/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Config/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Sequence/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Sequencer/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Monitor/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Driver/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Predictor/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Agent/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/ScoreBoard/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Environment/src
ALL_VERILOG_INCLUDE += $(PROGRAM_COUNTER_HVL_DIRECTORY)/Test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(PROGRAM_COUNTER_DIRECTORY)/../hdl/mips32_1_hdl_pkg.sv \
	$(PROGRAM_COUNTER_HDL_DIRECTORY)/program_counter.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(PROGRAM_COUNTER_HVL_DIRECTORY)/Interface/src/program_counter_interface.sv \
	$(PROGRAM_COUNTER_HVL_DIRECTORY)/program_counter_hvl_pkg.sv \
	$(PROGRAM_COUNTER_HVL_DIRECTORY)/program_counter_tb.sv
