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
ALU_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../../..)
ALU_IADTM_IP_DIRECTORY := $(IADTM_IP_DIRECTORY)
#------------------------------------------------------------------------------
ALU_TOPS := alu
#----------------------------------------------------------------------------------------
# Localism
ALU_HDL_DIRECTORY := $(abspath $(ALU_DIRECTORY)/hdl)
ALU_HVL_DIRECTORY := $(abspath $(ALU_DIRECTORY)/hvl)
ALU_INCLUDE := $(abspath $(ALU_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
include $(IADTM_IP_DIRECTORY)/units/BasicCombinationalLogic/inc/basic_combinational_logic_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/Math/fixed_point/inc/fixed_point_filelist.mk
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(ALU_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += $(ALU_HVL_DIRECTORY)/CModel/aluc_model.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(ALU_IADTM_IP_DIRECTORY)/units/CPU/mips32_1/hdl \
	$(ALU_INCLUDE) \
	$(ALU_HVL_DIRECTORY)/SequenceItems/src \
	$(ALU_HVL_DIRECTORY)/Config/src \
	$(ALU_HVL_DIRECTORY)/Sequence/src \
	$(ALU_HVL_DIRECTORY)/Sequencer/src \
	$(ALU_HVL_DIRECTORY)/Monitor/src \
	$(ALU_HVL_DIRECTORY)/Driver/src \
	$(ALU_HVL_DIRECTORY)/Predictor/src \
	$(ALU_HVL_DIRECTORY)/Agent/src \
	$(ALU_HVL_DIRECTORY)/ScoreBoard/src \
	$(ALU_HVL_DIRECTORY)/Environment/src \
	$(ALU_HVL_DIRECTORY)/Test/src \
	$(ALU_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(ALU_IADTM_IP_DIRECTORY)/units/CPU/mips32_1/hdl/mips32_1_hdl_pkg.sv \
	$(ALU_HDL_DIRECTORY)/alu_hdl_pkg.sv \
	$(ALU_HDL_DIRECTORY)/alu_add_subtract.sv \
	$(ALU_HDL_DIRECTORY)/alu_compare.sv \
	$(ALU_HDL_DIRECTORY)/alu_count.sv \
	$(ALU_HDL_DIRECTORY)/alu_shift.sv \
	$(ALU_HDL_DIRECTORY)/alu_multiply_divide.sv \
	$(ALU_HDL_DIRECTORY)/alu_logical.sv \
	$(ALU_HDL_DIRECTORY)/alu.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(ALU_HVL_DIRECTORY)/Interface/src/alu_interface.sv \
	$(ALU_HVL_DIRECTORY)/alu_hvl_pkg.sv \
	$(ALU_HVL_DIRECTORY)/alu_tb.sv
