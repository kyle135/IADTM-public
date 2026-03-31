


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
COPROCESSOR_0_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

COPROCESSOR_0_TOPS := COPROCESSOR_0
#----------------------------------------------------------------------------------------
# Localism
COPROCESSOR_0_HDL_DIRECTORY := $(abspath $(COPROCESSOR_0_DIRECTORY)/hdl)
COPROCESSOR_0_HVL_DIRECTORY := $(abspath $(COPROCESSOR_0_DIRECTORY)/hvl)
COPROCESSOR_0_INCLUDE := $(abspath $(COPROCESSOR_0_DIRECTORY)/inc)

COPROCESSOR_0_TOPS := coprocessor_0

#----------------------------------------------------------------------------------------
# Include submodules
# include $(COPROCESSOR_0_DIRECTORY)/alu/inc/alu_filelist.mk
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += 
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += 
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(COPROCESSOR_0_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(COPROCESSOR_0_HDL_DIRECTORY)/coprocessor_0_hdl_pkg.sv \
	$(COPROCESSOR_0_HDL_DIRECTORY)/coprocessor_0.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(COPROCESSOR_0_HVL_DIRECTORY)/coprocessor_0_hvl_pkg.sv \
	$(COPROCESSOR_0_HVL_DIRECTORY)/coprocessor_0_tb.sv
