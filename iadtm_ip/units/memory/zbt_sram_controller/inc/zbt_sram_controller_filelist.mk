
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     memory
# Unit Name:       zbt_sram_controller
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE                     := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY                   := $(dir $(CURRENT_MAKEFILE))
ZBT_SRAM_CONTROLLER_DIRECTORY        := $(abspath $(MAKEFILE_DIRECTORY)/..)
ZBT_SRAM_CONTROLLER_HDL_DIRECTORY    := $(abspath $(ZBT_SRAM_CONTROLLER_DIRECTORY)/hdl)
ZBT_SRAM_CONTROLLER_INCLUDE          := $(abspath $(ZBT_SRAM_CONTROLLER_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(ZBT_SRAM_CONTROLLER_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(ZBT_SRAM_CONTROLLER_HDL_DIRECTORY)/zbt_sram_controller.sv \
	$(ZBT_SRAM_CONTROLLER_HDL_DIRECTORY)/sram_walking_bist.sv
