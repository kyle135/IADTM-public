# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY            := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_SPI_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_spi/hdl)
AXIM_SPI_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_spi/inc)
AXIM_SPI_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_spi/hvl)

include $(abspath $(IADTM_IP_DIRECTORY)/units/peripheral/spi/inc/spi_filelist.mk)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE    += $(AXIM_SPI_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES  += \
        $(AXIM_SPI_HDL_DIRECTORY)/axim_spi.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES  += \
        $(AXIM_SPI_HVL_DIRECTORY)/axim_spi_tb.sv
