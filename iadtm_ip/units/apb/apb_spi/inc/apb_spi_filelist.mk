# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Locate our top-level paths
#------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
APB_SPI_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_SPI_HDL_DIRECTORY := $(abspath $(APB_SPI_DIRECTORY)/hdl)
APB_SPI_HVL_DIRECTORY := $(abspath $(APB_SPI_DIRECTORY)/hvl)
APB_SPI_INCLUDE := $(abspath $(APB_SPI_DIRECTORY)/inc)
APB_DIRECTORY := $(abspath $(APB_SPI_DIRECTORY)/..)

include $(abspath $(IADTM_IP_DIRECTORY)/units/peripheral/spi/inc/spi_filelist.mk)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_SPI_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_DIRECTORY)/hdl/apb_hdl_pkg.sv \
	$(APB_SPI_HDL_DIRECTORY)/apb_spi.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_SPI_HVL_DIRECTORY)/apb_spi_tb.sv \
	$(SPI_DIRECTORY)/hvl/spi_nor_model.sv
