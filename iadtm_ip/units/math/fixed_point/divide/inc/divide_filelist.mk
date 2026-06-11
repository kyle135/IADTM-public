#########################################################################################
# XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY:= $(dir $(CURRENT_MAKEFILE))
DIVIDE_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
DIVIDE_HDL_DIRECTORY := $(abspath $(DIVIDE_DIRECTORY)/hdl)
DIVIDE_HVL_DIRECTORY := $(abspath $(DIVIDE_DIRECTORY)/hvl)
DIVIDE_INC_DIRECTORY := $(abspath $(DIVIDE_DIRECTORY)/inc)

DIVIDE_MODELS := \
    Behavioral \
    DataFlow \
    Structural

DIVIDE_TOPS := \
    divide

#----------------------------------------------------------------------------------------
# Include submodules

#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(DIVIDE_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(DIVIDE_HVL_DIRECTORY)/c_model/divide.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
    $(DIVIDE_INC_DIRECTORY) \
    $(DIVIDE_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES     += \
    $(DIVIDE_HDL_DIRECTORY)/divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/restoring_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/non_restoring_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/radix4_srt_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/newton_raphson_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/goldschmidt_divide.sv \
    $(DIVIDE_HDL_DIRECTORY)/digit_recurrence_divide.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (compile order matters: interface -> package -> testbench)
#----------------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES      += \
    $(DIVIDE_HVL_DIRECTORY)/divide_sim_tb.sv
#----------------------------------------------------------------------------------------