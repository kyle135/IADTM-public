# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Locate our top-level paths
#------------------------------------------------------------------------------
SONY_SPC700_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
SONY_SPC700_MAKEFILE_DIRECTORY := $(dir $(SONY_SPC700_MAKEFILE))

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
SONY_SPC700_DIRECTORY := $(abspath $(SONY_SPC700_MAKEFILE_DIRECTORY)/..)
SONY_SPC700_HDL_DIRECTORY := $(abspath $(SONY_SPC700_DIRECTORY)/hdl)
SONY_SPC700_HVL_DIRECTORY := $(abspath $(SONY_SPC700_DIRECTORY)/hvl)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(SONY_SPC700_HDL_DIRECTORY)/sony_spc700.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(SONY_SPC700_HVL_DIRECTORY)/sony_spc700_cycles_tb.sv \
	$(SONY_SPC700_HVL_DIRECTORY)/sony_spc700_prog_tb.sv
