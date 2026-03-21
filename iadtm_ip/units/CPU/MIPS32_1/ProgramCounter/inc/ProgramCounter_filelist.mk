#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  Filelist for ProgramCounter module.
#-----------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
PROGRAMCOUNTER_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

PROGRAMCOUNTER_TOPS := ProgramCounter
#----------------------------------------------------------------------------------------
# Localism
PROGRAMCOUNTER_HDL_DIRECTORY := $(abspath $(PROGRAMCOUNTER_DIRECTORY)/hdl)
PROGRAMCOUNTER_HVL_DIRECTORY := $(abspath $(PROGRAMCOUNTER_DIRECTORY)/hvl)
PROGRAMCOUNTER_INCLUDE := $(abspath $(PROGRAMCOUNTER_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_INCLUDE)
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/SequenceItems/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Config/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Sequence/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Sequencer/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Monitor/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Driver/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Predictor/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Agent/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/ScoreBoard/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Environment/src
ALL_VERILOG_INCLUDE += $(PROGRAMCOUNTER_HVL_DIRECTORY)/Test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(PROGRAMCOUNTER_DIRECTORY)/../hdl/MIPS32_1_hdl_pkg.sv \
	$(PROGRAMCOUNTER_HDL_DIRECTORY)/ProgramCounter.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(PROGRAMCOUNTER_HVL_DIRECTORY)/Interface/src/ProgramCounter_Interface.sv \
	$(PROGRAMCOUNTER_HVL_DIRECTORY)/ProgramCounter_hvl_pkg.sv \
	$(PROGRAMCOUNTER_HVL_DIRECTORY)/ProgramCounter_tb.sv
