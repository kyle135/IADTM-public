#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_VIP_DIRECTORY          := $(abspath $(MAKEFILE_DIRECTORY)/../../..)
IADTM_IP_DIRECTORY           := $(abspath $(IADTM_IP_DIRECTORY)/../ip)
#----------------------------------------------------------------------------------------
# Localism
DDS_HVL_DIRECTORY            := $(abspath $(IADTM_VIP_DIRECTORY)/units/DDS/hvl)
DDS_HVL_INCLUDE              := $(abspath $(IADTM_VIP_DIRECTORY)/units/DDS/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories

#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HVL_FILES += \
	$(DDS_HVL_DIRECTORY)/DDS_tb.sv
#----------------------------------------------------------------------------------------
# Specify VHDL Files
export ALL_VHDL_HVL_FILES    += ""
