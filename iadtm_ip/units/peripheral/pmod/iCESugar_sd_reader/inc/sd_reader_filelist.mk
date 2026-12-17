# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
SD_READER_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
SD_READER_HDL_DIRECTORY := $(abspath $(SD_READER_DIRECTORY)/hdl)
SD_READER_HVL_DIRECTORY := $(abspath $(SD_READER_DIRECTORY)/hvl)
SD_READER_INCLUDE       := $(abspath $(SD_READER_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SD_READER_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SD_READER_HDL_DIRECTORY)/sd_reader.v \
	$(SD_READER_HDL_DIRECTORY)/spi_byte.v

ALL_VERILOG_HVL_FILES += \
	$(SD_READER_HVL_DIRECTORY)/sd_card_model.sv \
	$(SD_READER_HVL_DIRECTORY)/sd_reader_tb.sv
