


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
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
COPROCESSOR0_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

COPROCESSOR0_TOPS := COPROCESSOR0
#----------------------------------------------------------------------------------------
# Localism
COPROCESSOR0_HDL_DIRECTORY := $(abspath $(COPROCESSOR0_DIRECTORY)/hdl)
COPROCESSOR0_HVL_DIRECTORY := $(abspath $(COPROCESSOR0_DIRECTORY)/hvl)
COPROCESSOR0_INCLUDE := $(abspath $(COPROCESSOR0_DIRECTORY)/inc)

COPROCESSOR0_TOPS := CoProcessor0

#----------------------------------------------------------------------------------------
# Include submodules
# include $(COPROCESSOR0_DIRECTORY)/ALU/inc/ALU_filelist.mk
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += 
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += 
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(COPROCESSOR0_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(COPROCESSOR0_HDL_DIRECTORY)/CoProcessor0_hdl_pkg.sv \
	$(COPROCESSOR0_HDL_DIRECTORY)/CoProcessor0.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(COPROCESSOR0_HVL_DIRECTORY)/CoProcessor0_hvl_pkg.sv \
	$(COPROCESSOR0_HVL_DIRECTORY)/CoProcessor0_tb.sv
