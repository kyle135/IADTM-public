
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
    Multiply

#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(MULTIPLY_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += $(MULTIPLY_HVL_DIRECTORY)/CModel/Multiply.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
    $(MULTIPLY_INC_DIRECTORY) \
    $(MULTIPLY_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
ALL_VERILOG_HDL_FILES += $(MULTIPLY_HDL_DIRECTORY)/Multiply.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (compile order matters: interface -> package -> testbench)
ALL_VERILOG_HVL_FILES += \
    $(MULTIPLY_HVL_DIRECTORY)/Interface/src/MultiplyInterface.sv \
    $(MULTIPLY_HVL_DIRECTORY)/MultiplyHDL_pkg.sv \
    $(MULTIPLY_HVL_DIRECTORY)/Multiply_tb.sv
