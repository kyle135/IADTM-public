
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY:= $(dir $(CURRENT_MAKEFILE))
MULTIPLY_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
MULTIPLY_HDL_DIRECTORY := $(abspath $(MULTIPLY_DIRECTORY)/hdl)
MULTIPLY_HVL_DIRECTORY := $(abspath $(MULTIPLY_DIRECTORY)/hvl)
MULTIPLY_INC_DIRECTORY := $(abspath $(MULTIPLY_DIRECTORY)/inc)

MULTIPLY_MODELS := \
    Behavioral \
    DataFlow \
    Structural

MULTIPLY_TOPS := \
    multiply

#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(MULTIPLY_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += $(MULTIPLY_HVL_DIRECTORY)/c_model/multiply.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
    $(MULTIPLY_INC_DIRECTORY) \
    $(MULTIPLY_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
ALL_VERILOG_HDL_FILES += \
    $(MULTIPLY_HDL_DIRECTORY)/behavioral_multiply.sv \
    $(MULTIPLY_HDL_DIRECTORY)/array_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/shift_add_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/booth_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/wallace_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/dadda_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/karatsuba_multiplier.sv \
    $(MULTIPLY_HDL_DIRECTORY)/multiply.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (compile order matters: interface -> package -> testbench)
ALL_VERILOG_HVL_FILES += \
    $(MULTIPLY_HVL_DIRECTORY)/interface/src/multiply_interface.sv \
    $(MULTIPLY_HVL_DIRECTORY)/multiply_hdl_pkg.sv \
    $(MULTIPLY_HVL_DIRECTORY)/multiply_tb.sv
