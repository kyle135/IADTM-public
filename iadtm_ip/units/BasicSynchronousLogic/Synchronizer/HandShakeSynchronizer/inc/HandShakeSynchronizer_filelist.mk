#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
HANDSHAKESYNCHRONIZER_HDL_DIRECTORY   := $(abspath $(IADTM_IP_DIRECTORY)/units/Synchronizer/HandShakeSynchronizer/hdl)
HANDSHAKESYNCHRONIZER_HDL_INCLUDE     := $(abspath $(IADTM_IP_DIRECTORY)/units/Synchronizer/HandShakeSynchronizer/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(HANDSHAKESYNCHRONIZER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(HANDSHAKESYNCHRONIZER_HDL_DIRECTORY)/HandShakeSynchronizer.sv
