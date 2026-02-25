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
REGISTERS_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

REGISTERS_TOPS := Registers
#----------------------------------------------------------------------------------------
# Localism
REGISTERS_HDL_DIRECTORY := $(abspath $(REGISTERS_DIRECTORY)/hdl)
REGISTERS_HVL_DIRECTORY := $(abspath $(REGISTERS_DIRECTORY)/hvl)
REGISTERS_INCLUDE := $(abspath $(REGISTERS_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(REGISTERS_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(REGISTERS_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(REGISTERS_HDL_DIRECTORY)/Registers.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Include Directories
ALL_VERILOG_INCLUDE += \
	$(REGISTERS_HVL_DIRECTORY)/Config/src \
	$(REGISTERS_HVL_DIRECTORY)/SequenceItems/src \
	$(REGISTERS_HVL_DIRECTORY)/Sequencer/src \
	$(REGISTERS_HVL_DIRECTORY)/Driver/src \
	$(REGISTERS_HVL_DIRECTORY)/Monitor/src \
	$(REGISTERS_HVL_DIRECTORY)/Predictor/src \
	$(REGISTERS_HVL_DIRECTORY)/ScoreBoard/src \
	$(REGISTERS_HVL_DIRECTORY)/Agent/src \
	$(REGISTERS_HVL_DIRECTORY)/Environment/src \
	$(REGISTERS_HVL_DIRECTORY)/Sequence/src \
	$(REGISTERS_HVL_DIRECTORY)/Test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(REGISTERS_HVL_DIRECTORY)/Interface/src/Registers_Interface.sv \
	$(REGISTERS_HVL_DIRECTORY)/Registers_hvl_pkg.sv \
	$(REGISTERS_HVL_DIRECTORY)/Registers_tb.sv
