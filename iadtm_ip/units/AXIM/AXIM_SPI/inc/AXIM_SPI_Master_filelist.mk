#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_SPI_MASTER_HDL_DIRECTORY  := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_SPI_Master/hdl)
AXIM_SPI_MASTER_HDL_INCLUDE    := $(abspath $(IADTM_IP_DIRECTORY)/units/AXIM/AXIM_SPI_Master/inc)
#----------------------------------------------------------------------------------------
# Dependicism

#----------------------------------------------------------------------------------------
# Inclusionism
export ALL_VERILOG_INCLUDE     += $(AXIM_SPI_MASTER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(AXIM_SPI_MASTER_HDL_DIRECTORY)/AXIM_SPI_Master.sv
