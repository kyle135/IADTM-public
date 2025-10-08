#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
TWOSTAGESYNCHRONIZER_HDL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/Synchronizer/TwoStageSynchronizer/hdl)
TWOSTAGESYNCHRONIZER_HDL_INCLUDE     := $(abspath $(IADTM_IP_DIRECTORY)/units/Synchronizer/TwoStageSynchronizer/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(TWOSTAGESYNCHRONIZER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(TWOSTAGESYNCHRONIZER_HDL_DIRECTORY)/TwoStageSynchronizer.sv
