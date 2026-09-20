
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     peripheral
# Unit Name:       sysace
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE       := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY     := $(dir $(CURRENT_MAKEFILE))
SYSACE_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)
SYSACE_HDL_DIRECTORY   := $(abspath $(SYSACE_DIRECTORY)/hdl)
SYSACE_INCLUDE         := $(abspath $(SYSACE_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(SYSACE_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SYSACE_HDL_DIRECTORY)/sysace_mpu_controller.sv \
	$(SYSACE_HDL_DIRECTORY)/sysace_bist.sv
