# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
Z80_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)

Z80_TOPS := z80

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
Z80_HDL_DIRECTORY := $(abspath $(Z80_DIRECTORY)/hdl)
Z80_HVL_DIRECTORY := $(abspath $(Z80_DIRECTORY)/hvl)
Z80_INCLUDE       := $(abspath $(Z80_DIRECTORY)/inc)

#------------------------------------------------------------------------------
# No DPI C-model for z80
#------------------------------------------------------------------------------
ALL_C_INCLUDE  :=
ALL_C_FILES    :=

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += $(Z80_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files (dependency order: package first, top last)
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(Z80_HDL_DIRECTORY)/z80_pkg.sv \
	$(Z80_HDL_DIRECTORY)/z80_instruction_decode.sv \
	$(Z80_HDL_DIRECTORY)/z80_control_unit.sv \
	$(Z80_HDL_DIRECTORY)/z80_bus_interface.sv \
	$(Z80_HDL_DIRECTORY)/z80_alu.sv \
	$(Z80_HDL_DIRECTORY)/z80_pc_control.sv \
	$(Z80_HDL_DIRECTORY)/z80_register_file.sv \
	$(Z80_HDL_DIRECTORY)/z80_writeback_unit.sv \
	$(Z80_HDL_DIRECTORY)/z80.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(Z80_HVL_DIRECTORY)/z80_tb.sv
