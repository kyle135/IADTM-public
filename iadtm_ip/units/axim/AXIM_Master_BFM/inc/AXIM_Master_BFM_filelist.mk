#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_VIP_DIRECTORY            := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_MASTER_BFM_HVL_DIRECTORY := $(abspath $(IADTM_VIP_DIRECTORY)/units/AXIM/axim_master_bfm/hvl)
AXIM_MASTER_BFM_HVL_INCLUDE   := $(abspath $(IADTM_VIP_DIRECTORY)/units/AXIM/axim_master_bfm/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(AXIM_MASTER_BFM_HVL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HVL_FILES   += \
	$(AXIM_MASTER_BFM_HVL_DIRECTORY)/axim_master_bfm.sv
