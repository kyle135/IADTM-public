#------------------------------------------------------------------------------
# Locate our top-level paths
#------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
RICOH_5A22_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
RICOH_5A22_HDL_DIRECTORY := $(abspath $(RICOH_5A22_DIRECTORY)/hdl)
RICOH_5A22_HVL_DIRECTORY := $(abspath $(RICOH_5A22_DIRECTORY)/hvl)
RICOH_5A22_INCLUDE := $(abspath $(RICOH_5A22_DIRECTORY)/inc)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(RICOH_5A22_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(RICOH_5A22_HDL_DIRECTORY)/rico_5a22.sv \
	$(RICOH_5A22_HDL_DIRECTORY)/ricoh_5a22_alu.sv \
	$(RICOH_5A22_HDL_DIRECTORY)/ricoh_5a22_core.sv \
	$(RICOH_5A22_HDL_DIRECTORY)/ricoh_5a22_decoder.sv \
	$(RICOH_5A22_HDL_DIRECTORY)/ricoh_5a22_instruction_register.sv \
	$(RICOH_5A22_HDL_DIRECTORY)/ricoh_5a22_muldiv.sv \
	$(RICOH_5A22_HDL_DIRECTORY)/ricoh_5a22_register_file.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_alu_tb.sv \
	$(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_decoder_tb.sv \
	$(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_muldiv_tb.sv \
	$(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_regression_tb.sv \
	$(RICOH_5A22_HVL_DIRECTORY)/ricoh_5a22_register_file_tb.sv
