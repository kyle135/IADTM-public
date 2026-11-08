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

REGISTERS_TOPS := registers
#----------------------------------------------------------------------------------------
# Localism
REGISTERS_HDL_DIRECTORY := $(abspath $(REGISTERS_DIRECTORY)/hdl)
REGISTERS_HVL_DIRECTORY := $(abspath $(REGISTERS_DIRECTORY)/hvl)
REGISTERS_INCLUDE := $(abspath $(REGISTERS_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(REGISTERS_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(REGISTERS_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
# registers_hvl_pkg imports mips32_1_hdl_pkg (same path as data_memory's, so uniq drops repeats).
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv
ALL_VERILOG_HDL_FILES += \
	$(REGISTERS_HDL_DIRECTORY)/registers.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Include Directories
ALL_VERILOG_INCLUDE += \
	$(REGISTERS_HVL_DIRECTORY)/config/src \
	$(REGISTERS_HVL_DIRECTORY)/sequence_items/src \
	$(REGISTERS_HVL_DIRECTORY)/sequencer/src \
	$(REGISTERS_HVL_DIRECTORY)/driver/src \
	$(REGISTERS_HVL_DIRECTORY)/monitor/src \
	$(REGISTERS_HVL_DIRECTORY)/predictor/src \
	$(REGISTERS_HVL_DIRECTORY)/score_board/src \
	$(REGISTERS_HVL_DIRECTORY)/agent/src \
	$(REGISTERS_HVL_DIRECTORY)/environment/src \
	$(REGISTERS_HVL_DIRECTORY)/sequence/src \
	$(REGISTERS_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(REGISTERS_HVL_DIRECTORY)/interface/src/registers_interface.sv \
	$(REGISTERS_HVL_DIRECTORY)/registers_hvl_pkg.sv \
	$(REGISTERS_HVL_DIRECTORY)/registers_tb.sv
